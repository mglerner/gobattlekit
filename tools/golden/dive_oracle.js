// Answers questions about .pgdx files with pogodives.com's own engine, for generate_dive_goldens.py.
//
//     node dive_oracle.js <gopvpsim>/scripts/meta_report_engine.js < request.json > answer.json
//
// The engine decodes files, finds spreads and reads outcomes. Only the comparison of two copies is written
// here, because the site compares copies by its stat thresholds and not by outcomes.
'use strict';
const fs = require('fs');
const MR = require(process.argv[2]);

const read = path => MR.readCore(new Uint8Array(fs.readFileSync(path)));

/** One copy: its outcome by mode name, opponent name and scenario label. */
function outcomes(core, ivs, play) {
  const row = MR.findSpread(core, ...ivs), h = core.header, out = {};
  for (const m of h.modes.filter(m => MR.modePolicy(m) === play)) {
    out[m.name] = {};
    h.opponent_names.forEach((name, o) => {
      out[m.name][name] = {};
      h.scenarios.forEach((s, i) => { out[m.name][name][s.label] = MR.outcomeAt(core, m.index, o, i, row); });
    });
  }
  return out;
}

function records(core, ivs, play) {
  const all = outcomes(core, ivs, play), out = {};
  for (const mode of Object.keys(all)) {
    const flat = Object.values(all[mode]).flatMap(x => Object.values(x));
    out[mode] = [2, 1, 0].map(k => flat.filter(x => x === k).length);
  }
  return out;
}

function compare(a, b, mode) {
  const changes = [];
  for (const name of Object.keys(a[mode]).filter(n => n in b[mode])) {
    for (const label of Object.keys(a[mode][name])) {
      const from = a[mode][name][label], to = b[mode][name][label];
      if (from === to) continue;
      const by = Object.fromEntries(Object.keys(a).map(m => [m, [a[m][name][label], b[m][name][label]]]));
      const holds = Object.values(by).every(([x, y]) => Math.sign(y - x) === Math.sign(to - from));
      changes.push({ opponent: name, shields: label, from, to, by_mode: by, holds });
    }
  }
  const only = (x, y) => Object.keys(x[mode]).filter(n => !(n in y[mode]));
  return { changes, not_compared: only(a, b).concat(only(b, a)) };
}

(async () => {
  const ask = JSON.parse(fs.readFileSync(0, 'utf8')), cores = {}, answer = {};
  for (const [name, path] of Object.entries(ask.files)) cores[name] = await read(path);
  answer.records = ask.records.map(q => records(cores[q.file], q.ivs, q.play));
  answer.comparisons = ask.comparisons.map(q => compare(
    outcomes(cores[q.a.file], q.a.ivs, q.play), outcomes(cores[q.b.file], q.b.ivs, q.play), q.mode));
  answer.refusals = [];
  for (const data of ask.blobs) {
    let error = null;
    try { await MR.readCore(new Uint8Array(Buffer.from(data, 'base64'))); } catch (e) { error = e.message; }
    answer.refusals.push(error);
  }
  const index = MR.indexManifest(ask.manifest);
  answer.index = Object.entries(index).flatMap(([scope, mons]) => Object.values(mons).map(m => ({
    scope, species: m.species, shadow: m.shadow, moveset: m.moveset, file: m.core.file })));
  process.stdout.write(JSON.stringify(answer));
})();
