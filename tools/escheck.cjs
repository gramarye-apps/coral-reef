// Parse scripts as ES2020, what Chrome 95 (the newest Chrome on Android 5.1) fully supports.
const acorn = require('acorn');
const fs = require('fs');
for (const f of process.argv.slice(2)) {
  const src = fs.readFileSync(f, 'utf8');
  try {
    acorn.parse(src, { ecmaVersion: 2020 });
    console.log(f + ': parses as ES2020');
  } catch (e) {
    console.log(f + ': NOT ES2020: ' + e.message);
  }
}
