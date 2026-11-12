// Recomputes auto-attack.tsv from Forever's client tables on wago.tools.
// Run in a browser console on https://wago.tools (same origin, so fetch works;
// curl from an agent's shell was refused). Set BUILD to the client's version
// (.build.info, product "wowf") and WANT to "CL|Spell;CL|Spell;..." (the
// attack spells of class-spells.tsv). Prints the TSV body.
const BUILD = '1.60.1.70888';
const WANT = 'PA|Holy Strike;PA|Judgement';

// Spell attribute bits (names as Wowhead shows them under "Flags"):
const INITIATES_COMBAT = [1, 0x200];     // Attributes_1: starts auto attack on press
const POST_CAST = [2, 0x100000];         // Attributes_2: starts it after the cast
const NEXT_SWING = [[0, 0x4], [0, 0x400]]; // Attributes_0: on next swing (Heroic Strike)

function csv(t) {
  const rows = []; let row = [], f = '', q = false;
  for (let i = 0; i < t.length; i++) {
    const ch = t[i];
    if (q) { if (ch == '"') { if (t[i + 1] == '"') { f += '"'; i++ } else q = false } else f += ch }
    else if (ch == '"') q = true;
    else if (ch == ',') { row.push(f); f = '' }
    else if (ch == '\n') { row.push(f); rows.push(row); row = []; f = '' }
    else if (ch != '\r') f += ch;
  }
  if (f || row.length) { row.push(f); rows.push(row) }
  return rows;
}
const table = async name => csv(await (await fetch(`/db2/${name}/csv?build=${BUILD}`)).text());

const [misc, names, sla] = await Promise.all(['SpellMisc', 'SpellName', 'SkillLineAbility'].map(table));
// Only spells some skill line teaches; drops NPC spells of the same name.
const taught = new Set(sla.slice(1).map(r => r[sla[0].indexOf('Spell')]));
const byName = {};
for (const [id, name] of names.slice(1)) if (taught.has(id)) (byName[name] = byName[name] || []).push(id);
const col = k => misc[0].indexOf(k);
const attrs = {};
for (const r of misc.slice(1)) attrs[r[col('SpellID')]] = [0, 1, 2].map(i => +r[col('Attributes_' + i)]);
const has = (a, [i, bit]) => (a[i] & bit) != 0;

const out = [];
for (const pair of WANT.split(';')) {
  const [cls, spell] = pair.split('|');
  const ids = (byName[spell.replace(' (Bear)', '')] || []).filter(id => attrs[id]);
  const count = test => ids.filter(id => test(attrs[id])).length;
  out.push([cls, spell, ids.length, count(a => has(a, INITIATES_COMBAT)), count(a => has(a, POST_CAST)),
    count(a => NEXT_SWING.some(b => has(a, b)))].join('\t'));
}
console.log(out.join('\n'));
