const express = require('express');
const Database = require('better-sqlite3');
const fs = require('fs');
const path = require('path');
const { PORT, DB_PATH } = require('./server/env');
const { startBackupScheduler } = require('./server/backup-scheduler');

fs.mkdirSync(path.dirname(DB_PATH), { recursive: true });

const db = new Database(DB_PATH);
db.pragma('journal_mode = WAL');
db.pragma('foreign_keys = ON');
db.exec(`
  CREATE TABLE IF NOT EXISTS words (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word TEXT NOT NULL COLLATE NOCASE UNIQUE,
    meaning TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
  );

  CREATE TABLE IF NOT EXISTS tags (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL COLLATE NOCASE UNIQUE,
    is_default INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (datetime('now', 'localtime'))
  );

  CREATE TABLE IF NOT EXISTS word_tags (
    word_id INTEGER NOT NULL,
    tag_id INTEGER NOT NULL,
    PRIMARY KEY (word_id, tag_id),
    FOREIGN KEY (word_id) REFERENCES words(id) ON DELETE CASCADE,
    FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE
  );
`);

// Migration: keep existing word/tag data intact while adding translation candidates.
const wordColumns = db.prepare('PRAGMA table_info(words)').all();
if (!wordColumns.some((column) => column.name === 'candidates')) {
  db.exec("ALTER TABLE words ADD COLUMN candidates TEXT NOT NULL DEFAULT '[]'");
}

const app = express();
app.use(express.json());
app.use(express.static(path.join(__dirname, 'public')));

const FALLBACK_DICTIONARY = {
  apple: '苹果',
  book: '书',
  hello: '你好',
  world: '世界',
  computer: '计算机',
  test: '测试',
  word: '单词',
  translation: '翻译',
  language: '语言',
  meaning: '含义',
  study: '学习',
  learn: '学习',
  good: '好的',
  morning: '早晨',
};

function decodeBasicEntities(text) {
  return String(text)
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&amp;/g, '&')
    .trim();
}

async function getTranslationCandidates(word) {
  const normalized = word.toLowerCase();
  const candidates = [];
  const seen = new Set();

  const addCandidate = (value) => {
    const text = decodeBasicEntities(value || '');
    if (!text || text.includes('\ufffd') || text.toLowerCase() === normalized) return;
    const key = text.toLowerCase();
    if (seen.has(key)) return;
    seen.add(key);
    candidates.push(text);
  };

  if (FALLBACK_DICTIONARY[normalized]) addCandidate(FALLBACK_DICTIONARY[normalized]);

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8000);

  try {
    const url = `https://api.mymemory.translated.net/get?q=${encodeURIComponent(word)}&langpair=en%7Czh-CN`;
    const response = await fetch(url, { signal: controller.signal });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);

    const data = await response.json();
    addCandidate(data?.responseData?.translatedText);

    const matches = Array.isArray(data?.matches) ? data.matches : [];
    matches
      .slice()
      .sort((a, b) => Number(b?.quality || 0) - Number(a?.quality || 0))
      .forEach((match) => addCandidate(match?.translation));

    return candidates.slice(0, 6);
  } catch (error) {
    console.warn(`Translation failed for "${word}": ${error.message}`);
    return candidates;
  } finally {
    clearTimeout(timeout);
  }
}

function tagToJson(row) {
  return { id: row.id, name: row.name, isDefault: Boolean(row.is_default) };
}

function getTagsForWord(wordId) {
  return db
    .prepare(`
      SELECT t.id, t.name
      FROM tags t
      JOIN word_tags wt ON wt.tag_id = t.id
      WHERE wt.word_id = ?
      ORDER BY t.id ASC
    `)
    .all(wordId)
    .map((row) => ({ id: row.id, name: row.name }));
}

function parseCandidates(raw) {
  try {
    const parsed = JSON.parse(raw || '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch (error) {
    return [];
  }
}

function rowToWord(row) {
  return {
    id: row.id,
    word: row.word,
    meaning: row.meaning,
    createdAt: row.created_at,
    tags: getTagsForWord(row.id),
    candidates: parseCandidates(row.candidates),
  };
}

function applyDefaultTags(wordId) {
  const defaults = db.prepare('SELECT id FROM tags WHERE is_default = 1').all();
  const insert = db.prepare('INSERT OR IGNORE INTO word_tags (word_id, tag_id) VALUES (?, ?)');
  defaults.forEach((tag) => insert.run(wordId, tag.id));
}

app.get('/api/tags', (_req, res) => {
  try {
    const tags = db.prepare('SELECT id, name, is_default FROM tags ORDER BY id ASC').all().map(tagToJson);
    res.json({ ok: true, tags });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '读取标签失败' });
  }
});

app.post('/api/tags', (req, res) => {
  try {
    const name = typeof req.body?.name === 'string' ? req.body.name.trim() : '';
    if (!name) {
      return res.status(400).json({ ok: false, message: '标签名不能为空' });
    }

    const existing = db.prepare('SELECT id FROM tags WHERE name = ? COLLATE NOCASE').get(name);
    if (existing) {
      return res.status(409).json({ ok: false, message: `标签已存在：${name}` });
    }

    const isDefault = req.body?.isDefault === true ? 1 : 0;
    const info = db.prepare('INSERT INTO tags (name, is_default) VALUES (?, ?)').run(name, isDefault);
    const created = db.prepare('SELECT id, name, is_default FROM tags WHERE id = ?').get(info.lastInsertRowid);

    res.status(201).json({ ok: true, message: `已创建标签：${name}`, tag: tagToJson(created) });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '创建标签失败' });
  }
});

app.patch('/api/tags/:id', (req, res) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) {
      return res.status(400).json({ ok: false, message: '无效的标签' });
    }

    const current = db.prepare('SELECT id, name, is_default FROM tags WHERE id = ?').get(id);
    if (!current) {
      return res.status(404).json({ ok: false, message: '未找到该标签' });
    }

    const name = typeof req.body?.name === 'string' ? req.body.name.trim() : current.name;
    if (!name) {
      return res.status(400).json({ ok: false, message: '标签名不能为空' });
    }

    const duplicate = db
      .prepare('SELECT id FROM tags WHERE name = ? COLLATE NOCASE AND id <> ?')
      .get(name, id);
    if (duplicate) {
      return res.status(409).json({ ok: false, message: `标签已存在：${name}` });
    }

    const isDefault = typeof req.body?.isDefault === 'boolean'
      ? (req.body.isDefault ? 1 : 0)
      : current.is_default;

    db.prepare('UPDATE tags SET name = ?, is_default = ? WHERE id = ?').run(name, isDefault, id);
    const updated = db.prepare('SELECT id, name, is_default FROM tags WHERE id = ?').get(id);

    res.json({ ok: true, message: '标签已更新', tag: tagToJson(updated) });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '更新标签失败' });
  }
});

app.delete('/api/tags/:id', (req, res) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) {
      return res.status(400).json({ ok: false, message: '无效的标签' });
    }

    const info = db.prepare('DELETE FROM tags WHERE id = ?').run(id);
    if (info.changes === 0) {
      return res.status(404).json({ ok: false, message: '未找到该标签' });
    }

    res.json({ ok: true, message: '标签已删除', id });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '删除标签失败' });
  }
});

app.get('/api/words', (_req, res) => {
  try {
    const rows = db.prepare('SELECT id, word, meaning, created_at, candidates FROM words ORDER BY id ASC').all();
    res.json({ ok: true, words: rows.map(rowToWord) });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '读取单词本失败' });
  }
});

app.post('/api/translate', async (req, res) => {
  try {
    const word = typeof req.body?.word === 'string' ? req.body.word.trim().replace(/\s+/g, ' ') : '';
    if (!word) {
      return res.status(400).json({ ok: false, message: '输入为空，已忽略' });
    }

    const candidates = await getTranslationCandidates(word);
    res.json({ ok: true, word, candidates });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '获取释义失败' });
  }
});

app.post('/api/words', (req, res) => {
  try {
    const rawWord = typeof req.body?.word === 'string' ? req.body.word : '';
    const word = rawWord.trim().replace(/\s+/g, ' ');

    if (!word) {
      return res.status(400).json({ ok: false, message: '输入为空，已忽略' });
    }

    const existing = db
      .prepare('SELECT id, word, meaning FROM words WHERE word = ? COLLATE NOCASE')
      .get(word);

    if (existing) {
      return res.status(409).json({
        ok: false,
        message: `单词已存在：${existing.word}`,
        existing,
      });
    }

    const meaning = typeof req.body?.meaning === 'string' ? req.body.meaning.trim() : '';
    const info = db.prepare('INSERT INTO words (word, meaning) VALUES (?, ?)').run(word, meaning);
    const wordId = Number(info.lastInsertRowid);

    applyDefaultTags(wordId);

    const created = db.prepare('SELECT id, word, meaning, created_at, candidates FROM words WHERE id = ?').get(wordId);
    res.status(201).json({
      ok: true,
      message: `已添加 ${word}（释义待补充）`,
      word: rowToWord(created),
    });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '添加单词失败' });
  }
});

app.patch('/api/words/:id', (req, res) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) {
      return res.status(400).json({ ok: false, message: '无效的单词记录' });
    }

    const current = db.prepare('SELECT meaning, candidates FROM words WHERE id = ?').get(id);
    if (!current) {
      return res.status(404).json({ ok: false, message: '未找到该单词记录' });
    }

    const meaning = typeof req.body?.meaning === 'string' ? req.body.meaning.trim() : current.meaning;
    const candidates = Array.isArray(req.body?.candidates)
      ? req.body.candidates.slice(0, 6).map((item) => String(item).trim()).filter(Boolean)
      : parseCandidates(current.candidates);

    db.prepare('UPDATE words SET meaning = ?, candidates = ? WHERE id = ?')
      .run(meaning, JSON.stringify(candidates), id);

    const updated = db.prepare('SELECT id, word, meaning, created_at, candidates FROM words WHERE id = ?').get(id);
    res.json({ ok: true, message: '释义已更新', word: rowToWord(updated) });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '更新释义失败' });
  }
});

app.patch('/api/words/:id/tags', (req, res) => {
  try {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) {
      return res.status(400).json({ ok: false, message: '无效的单词记录' });
    }

    const word = db.prepare('SELECT id FROM words WHERE id = ?').get(id);
    if (!word) {
      return res.status(404).json({ ok: false, message: '未找到该单词记录' });
    }

    const tagIds = Array.isArray(req.body?.tagIds)
      ? [...new Set(req.body.tagIds.map(Number).filter(Number.isInteger))]
      : [];

    if (tagIds.length) {
      const placeholders = tagIds.map(() => '?').join(',');
      const found = db.prepare(`SELECT id FROM tags WHERE id IN (${placeholders})`).all(...tagIds);
      if (found.length !== tagIds.length) {
        return res.status(400).json({ ok: false, message: '包含不存在的标签' });
      }
    }

    const remove = db.prepare('DELETE FROM word_tags WHERE word_id = ?');
    const add = db.prepare('INSERT INTO word_tags (word_id, tag_id) VALUES (?, ?)');

    const transaction = db.transaction(() => {
      remove.run(id);
      tagIds.forEach((tagId) => add.run(id, tagId));
    });
    transaction();

    const updated = db.prepare('SELECT id, word, meaning, created_at, candidates FROM words WHERE id = ?').get(id);
    res.json({ ok: true, message: '标签已更新', word: rowToWord(updated) });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '更新标签失败' });
  }
});

app.delete('/api/words/:id', (req, res) => {
  try {
    const id = Number(req.params.id);

    if (!Number.isInteger(id)) {
      return res.status(400).json({ ok: false, message: '无效的单词记录' });
    }

    const info = db.prepare('DELETE FROM words WHERE id = ?').run(id);
    if (info.changes === 0) {
      return res.status(404).json({ ok: false, message: '未找到该单词记录' });
    }

    res.json({ ok: true, message: '单词已删除', id });
  } catch (error) {
    console.error(error);
    res.status(500).json({ ok: false, message: '删除单词失败' });
  }
});

startBackupScheduler();

app.listen(PORT, () => {
  console.log(`Wordbook is running at http://localhost:${PORT}`);
});
