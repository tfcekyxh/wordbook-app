const fs = require('fs');
const path = require('path');
const Database = require('better-sqlite3');
const { DB_PATH } = require('./env');

// Consistent snapshots only. Copying the main .db file can miss WAL transactions.
const BACKUP_DIR = path.join(path.dirname(DB_PATH), 'backups');

function stamp() {
  return new Date().toISOString().replace(/[:.]/g, '-');
}

function quote(value) {
  return `'${String(value).replace(/'/g, "''")}'`;
}

/** Create a VACUUM INTO snapshot and keep it as a local backup file. */
function createSnapshot() {
  fs.mkdirSync(BACKUP_DIR, { recursive: true });

  const file = path.join(BACKUP_DIR, `wordbook-${stamp()}.db`);
  const db = new Database(DB_PATH);

  try {
    db.exec(`VACUUM INTO ${quote(file)}`);
  } finally {
    db.close();
  }

  return {
    file,
    filename: path.basename(file),
    cleanup: () => {},
  };
}

module.exports = {
  BACKUP_DIR,
  createSnapshot,
  stamp,
};
