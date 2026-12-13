const form = document.getElementById('wordForm');
const wordInput = document.getElementById('wordInput');
const statusEl = document.getElementById('status');
const listEl = document.getElementById('wordList');
const countEl = document.getElementById('count');
const searchInput = document.getElementById('searchInput');

const meaningSheet = document.getElementById('meaningSheet');
const sheetTitle = document.getElementById('sheetTitle');
const candidateList = document.getElementById('candidateList');
const customForm = document.getElementById('customMeaningForm');
const customMeaningInput = document.getElementById('customMeaningInput');
const saveMeaningBtn = document.getElementById('saveMeaningBtn');

const tagPickerSheet = document.getElementById('tagPickerSheet');
const tagPickerTitle = document.getElementById('tagPickerTitle');
const tagPickerList = document.getElementById('tagPickerList');
const newTagInput = document.getElementById('newTagInput');
const addTagBtn = document.getElementById('addTagBtn');
const saveWordTagsBtn = document.getElementById('saveWordTagsBtn');

const ICONS = {
  tag: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M20.6 13.4 12 22l-9-9V3h10l7.6 7.6a2 2 0 0 1 0 2.8Z"/><circle cx="7.5" cy="7.5" r="1.3"/></svg>',
  swap: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 8h13l-3-3m3 3-3 3M20 16H7l3 3m-3-3 3-3"/></svg>',
  trash: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h16M9 7V4h6v3m-8 0 1 13h8l1-13"/></svg>',
  plus: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',
  check: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 13l4 4L19 7"/></svg>',
  star: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="m12 3 2.7 5.6 6.1.9-4.4 4.3 1 6.1-5.4-2.9-5.4 2.9 1-6.1L3.2 9.5l6.1-.9L12 3Z"/></svg>',
};

let statusTimer = null;
let words = [];
let tags = [];
let pendingRecord = null;
let pickerRecord = null;

function icon(name) {
  return ICONS[name];
}

function showStatus(message, type = 'info') {
  clearTimeout(statusTimer);
  statusEl.textContent = message;
  statusEl.className = `status show ${type}`;
  statusTimer = setTimeout(() => {
    statusEl.className = 'status';
  }, 3000);
}

function updateCount() {
  countEl.textContent = String(words.length);
}

function getCard(id) {
  return listEl.querySelector(`.word-card[data-id="${id}"]`);
}

function getCardInput(id) {
  const card = getCard(id);
  return card ? card.querySelector('.meaning-input') : null;
}

function buildTagChips(wordTags) {
  const fragment = document.createDocumentFragment();

  (wordTags || []).forEach((tag) => {
    const chip = document.createElement('span');
    chip.className = 'tag-chip';
    chip.textContent = tag.name;
    fragment.appendChild(chip);
  });

  return fragment;
}

function buildTagTrigger(record) {
  const trigger = document.createElement('button');
  trigger.type = 'button';
  trigger.className = 'tag-trigger';
  trigger.setAttribute('aria-label', `编辑 ${record.word} 标签`);
  trigger.appendChild(buildTagChips(record.tags));
  trigger.addEventListener('click', () => openTagPicker(record));
  return trigger;
}

function updateCardTags(record) {
  const card = getCard(record.id);
  if (!card) return;

  const oldTrigger = card.querySelector('.tag-trigger');
  if (oldTrigger) oldTrigger.remove();

  if (record.tags && record.tags.length) {
    const meaningInput = card.querySelector('.meaning-input');
    card.insertBefore(buildTagTrigger(record), meaningInput);
  }
}

function renderEmptyState() {
  listEl.innerHTML = '';

  const empty = document.createElement('div');
  empty.className = 'empty-state';

  const mark = document.createElement('div');
  mark.className = 'empty-mark';
  mark.textContent = 'A';

  const text = document.createElement('p');
  text.textContent = '空';

  empty.appendChild(mark);
  empty.appendChild(text);
  listEl.appendChild(empty);
}

async function updateMeaning(record, meaning, silent = false, candidates = null) {
  try {
    const response = await fetch(`/api/words/${record.id}`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(candidates ? { meaning, candidates } : { meaning }),
    });
    const data = await response.json();

    if (!response.ok || !data.ok) {
      throw new Error(data.message || '更新失败');
    }

    record.meaning = data.word.meaning;
    record.tags = data.word.tags || [];
    record.candidates = data.word.candidates || [];
    record._loading = false;

    renderWords();

    if (!silent) showStatus(meaning ? '已保存' : '已清空', 'success');
    return true;
  } catch (error) {
    if (!silent) showStatus(error.message, 'error');
    return false;
  }
}

function createCard(record) {
  const card = document.createElement('article');
  card.className = 'word-card';
  card.dataset.id = String(record.id);

  const top = document.createElement('div');
  top.className = 'word-top';

  const wordText = document.createElement('button');
  wordText.type = 'button';
  wordText.className = 'word-text-btn';
  wordText.textContent = record.word;
  wordText.setAttribute('aria-label', `编辑 ${record.word} 标签`);
  wordText.addEventListener('click', () => openTagPicker(record));

  const actions = document.createElement('div');
  actions.className = 'word-actions';

  const index = document.createElement('span');
  index.className = 'word-index';
  index.textContent = `#${record.id}`;

  let altBtn = null;
  if (record.candidates && record.candidates.length > 1) {
    altBtn = document.createElement('button');
    altBtn.type = 'button';
    altBtn.className = 'icon-btn alt-btn';
    altBtn.innerHTML = icon('swap');
    altBtn.setAttribute('aria-label', `替换 ${record.word} 的释义`);
    altBtn.addEventListener('click', () => openReviewSheet(record, record.candidates));
  }

  const deleteBtn = document.createElement('button');
  deleteBtn.type = 'button';
  deleteBtn.className = 'icon-btn delete-btn';
  deleteBtn.innerHTML = icon('trash');
  deleteBtn.setAttribute('aria-label', `删除 ${record.word}`);
  deleteBtn.addEventListener('click', async () => {
    if (!window.confirm(`删除 “${record.word}”？`)) return;

    try {
      const response = await fetch(`/api/words/${record.id}`, { method: 'DELETE' });
      const data = await response.json();

      if (!response.ok || !data.ok) {
        throw new Error(data.message || '删除失败');
      }

      words = words.filter((item) => item.id !== record.id);
      card.remove();
      if (!words.length) renderEmptyState();
      updateCount();
      showStatus('已删除', 'success');
    } catch (error) {
      showStatus(error.message, 'error');
    }
  });

  actions.appendChild(index);
  if (altBtn) actions.appendChild(altBtn);
  actions.appendChild(deleteBtn);
  top.appendChild(wordText);
  top.appendChild(actions);
  card.appendChild(top);

  const meaningInput = document.createElement('input');
  meaningInput.className = 'meaning-input';
  meaningInput.type = 'text';
  meaningInput.value = record.meaning || '';
  meaningInput.placeholder = record._loading ? '…' : '释义';
  meaningInput.setAttribute('aria-label', `${record.word} 的中文释义`);

  meaningInput.addEventListener('blur', () => updateMeaning(record, meaningInput.value.trim()));
  meaningInput.addEventListener('keydown', (event) => {
    if (event.key === 'Enter') {
      event.preventDefault();
      meaningInput.blur();
    }
  });

  if (record.tags && record.tags.length) {
    card.appendChild(buildTagTrigger(record));
  }
  card.appendChild(meaningInput);
  return card;
}

function renderWords() {
  const query = searchInput.value.trim().toLowerCase();
  const visibleWords = query
    ? words.filter((record) => {
        const fields = [
          record.word,
          record.meaning,
          ...(record.tags || []).map((tag) => tag.name),
        ];
        return fields.some((field) => String(field || '').toLowerCase().includes(query));
      })
    : words;

  listEl.innerHTML = '';

  if (!visibleWords.length) {
    renderEmptyState();
  } else {
    visibleWords.forEach((record) => listEl.appendChild(createCard(record)));
  }

  updateCount();
}

async function fetchCandidates(word) {
  const response = await fetch('/api/translate', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ word }),
  });
  const data = await response.json();

  if (!response.ok || !data.ok) {
    throw new Error(data.message || '获取释义失败');
  }

  return data.candidates || [];
}

async function fillMeaningInBackground(record) {
  try {
    const candidates = await fetchCandidates(record.word);
    const input = getCardInput(record.id);

    if (!input || input.value.trim()) return;

    await updateMeaning(record, candidates[0] || '', true, candidates);
  } catch (error) {
    const input = getCardInput(record.id);
    if (input) input.placeholder = '释义';
  }
}

function closeSheet(name) {
  if (name === 'meaningSheet') {
    meaningSheet.hidden = true;
    pendingRecord = null;
  } else if (name === 'tagPickerSheet') {
    tagPickerSheet.hidden = true;
    pickerRecord = null;
  }
  wordInput.focus();
}

function openReviewSheet(record, candidates) {
  pendingRecord = record;
  sheetTitle.textContent = '释义';
  candidateList.innerHTML = '';

  candidates.forEach((candidate) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'candidate-btn';
    button.textContent = candidate;
    button.addEventListener('click', async () => {
      if (!pendingRecord) return;
      const current = pendingRecord;
      closeSheet('meaningSheet');
      await updateMeaning(current, candidate);
    });
    candidateList.appendChild(button);
  });

  customMeaningInput.value = record.meaning || '';
  meaningSheet.hidden = false;
  setTimeout(() => customMeaningInput.focus(), 50);
}

function renderTagPicker() {
  if (!pickerRecord) return;

  tagPickerTitle.textContent = '标签';
  tagPickerList.innerHTML = '';
  const selectedIds = new Set((pickerRecord.tags || []).map((tag) => tag.id));

  if (!tags.length) {
    const empty = document.createElement('div');
    empty.className = 'tag-picker-empty';
    empty.textContent = '空';
    tagPickerList.appendChild(empty);
    return;
  }

  tags.forEach((tag) => {
    const row = document.createElement('div');
    row.className = 'tag-check-item';

    const checkbox = document.createElement('input');
    checkbox.type = 'checkbox';
    checkbox.checked = selectedIds.has(tag.id);
    checkbox.dataset.tagId = String(tag.id);

    const name = document.createElement('span');
    name.textContent = tag.name;

    const starBtn = document.createElement('button');
    starBtn.type = 'button';
    starBtn.className = `tag-default-btn${tag.isDefault ? ' active' : ''}`;
    starBtn.innerHTML = icon('star');
    starBtn.setAttribute('aria-label', tag.isDefault ? '取消默认' : '设为默认');
    starBtn.addEventListener('click', async (event) => {
      event.preventDefault();
      try {
        const response = await fetch(`/api/tags/${tag.id}`, {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ isDefault: !tag.isDefault }),
        });
        const data = await response.json();

        if (!response.ok || !data.ok) {
          throw new Error(data.message || '更新失败');
        }

        tags = tags.map((item) => (item.id === tag.id ? data.tag : item));
        renderTagPicker();
        showStatus(data.tag.isDefault ? '已设为默认' : '已取消默认', 'success');
      } catch (error) {
        showStatus(error.message, 'error');
      }
    });

    row.appendChild(checkbox);
    row.appendChild(name);
    row.appendChild(starBtn);
    tagPickerList.appendChild(row);
  });
}

function openTagPicker(record) {
  pickerRecord = record;
  newTagInput.value = '';
  renderTagPicker();
  tagPickerSheet.hidden = false;
  setTimeout(() => newTagInput.focus(), 50);
}

async function saveTagPicker() {
  if (!pickerRecord) return;

  const tagIds = [...tagPickerList.querySelectorAll('input[type="checkbox"]:checked')]
    .map((input) => Number(input.dataset.tagId))
    .filter(Number.isInteger);

  try {
    const response = await fetch(`/api/words/${pickerRecord.id}/tags`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ tagIds }),
    });
    const data = await response.json();

    if (!response.ok || !data.ok) {
      throw new Error(data.message || '保存失败');
    }

    const record = pickerRecord;
    record.tags = data.word.tags || [];
    renderWords();
    closeSheet('tagPickerSheet');
    showStatus('已更新', 'success');
  } catch (error) {
    showStatus(error.message, 'error');
  }
}

async function submitWord(event) {
  event.preventDefault();

  const word = wordInput.value.trim().replace(/\s+/g, ' ');

  if (!word) {
    showStatus('空', 'info');
    wordInput.value = '';
    wordInput.focus();
    return;
  }

  if (words.some((item) => item.word.toLowerCase() === word.toLowerCase())) {
    showStatus(`已存在：${word}`, 'error');
    wordInput.value = '';
    wordInput.focus();
    return;
  }

  wordInput.value = '';
  searchInput.value = '';
  wordInput.focus();

  try {
    const response = await fetch('/api/words', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ word }),
    });
    const data = await response.json();

    if (response.status === 409) {
      showStatus(data.message, 'error');
      return;
    }

    if (!response.ok || !data.ok) {
      throw new Error(data.message || '添加失败');
    }

    const record = data.word;
    record._loading = true;
    words.push(record);

    const empty = listEl.querySelector('.empty-state');
    if (empty) empty.remove();

    listEl.appendChild(createCard(record));
    updateCount();
    showStatus('已添加', 'success');
    listEl.lastElementChild?.scrollIntoView({ behavior: 'smooth', block: 'nearest' });

    fillMeaningInBackground(record);
  } catch (error) {
    showStatus(`添加失败：${error.message}`, 'error');
  }
}

async function loadWords() {
  try {
    const response = await fetch('/api/words');
    const data = await response.json();

    if (!response.ok || !data.ok) {
      throw new Error(data.message || '加载失败');
    }

    words = data.words;
    renderWords();
  } catch (error) {
    showStatus('加载失败', 'error');
  }
}

async function loadTags() {
  try {
    const response = await fetch('/api/tags');
    const data = await response.json();

    if (!response.ok || !data.ok) {
      throw new Error(data.message || '加载标签失败');
    }

    tags = data.tags;
  } catch (error) {
    showStatus('加载失败', 'error');
  }
}

document.querySelectorAll('[data-close-sheet]').forEach((element) => {
  element.addEventListener('click', () => closeSheet(element.dataset.closeSheet));
});

saveMeaningBtn.innerHTML = icon('check');
addTagBtn.innerHTML = icon('plus');
saveWordTagsBtn.innerHTML = icon('check');

addTagBtn.addEventListener('click', async () => {
  const name = newTagInput.value.trim();
  if (!name) return;

  try {
    const response = await fetch('/api/tags', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name }),
    });
    const data = await response.json();

    if (!response.ok || !data.ok) {
      throw new Error(data.message || '创建失败');
    }

    tags.push(data.tag);
    newTagInput.value = '';
    renderTagPicker();
    showStatus('已创建', 'success');
  } catch (error) {
    showStatus(error.message, 'error');
  }
});

customForm.addEventListener('submit', (event) => {
  event.preventDefault();
  if (!pendingRecord) return;
  const current = pendingRecord;
  closeSheet('meaningSheet');
  updateMeaning(current, customMeaningInput.value.trim());
});

searchInput.addEventListener('input', renderWords);
saveWordTagsBtn.addEventListener('click', saveTagPicker);
form.addEventListener('submit', submitWord);
loadTags();
loadWords();
