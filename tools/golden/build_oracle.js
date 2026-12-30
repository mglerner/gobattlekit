// Groups spreads by build with pogodives.com's own code, for generate_build_goldens.py.
//
//     node build_oracle.js <gopvpsim>/scripts/deep_dive_engine.js < request.json > answer.json
//
// The engine is a page script and cannot be loaded without a page, so the functions that group a player's
// collection are cut out of it by name and run unchanged.
'use strict';
const fs = require('fs');
const source = fs.readFileSync(process.argv[2], 'utf8');

const NAMES = ['_wbMask', '_wbBit', '_wbBuildOf', '_wbFamilies', '_wbOwnWhere', '_wbOwnGroupName', '_wbBuildName',
               '_wbFamilyName'];
const functions = NAMES.map(name => {
  const found = source.match(new RegExp(`^function ${name}\\(.*?^}$`, 'gms')) || [];
  if (found.length !== 1) throw new Error(`${name}: found ${found.length} times`);
  return found[0];
});
const site = new Function(`var _wbMaskCache = {};\n${functions.join('\n')}\nreturn {${NAMES.join(', ')}};`)();

const ask = JSON.parse(fs.readFileSync(0, 'utf8'));
// For each page and preset, the group names it has, and for every spread the position of its group.
process.stdout.write(JSON.stringify(ask.map(bp => Object.fromEntries(
  Object.entries(bp.presets).map(([key, block]) => {
    const pay = { bp }, names = [], groups = [];
    for (let i = 0; i < 4096; i++) {
      const name = site._wbOwnGroupName(pay, block, site._wbOwnWhere(pay, block, i));
      if (!names.includes(name)) names.push(name);
      groups.push(names.indexOf(name));
    }
    return [key, { names, groups }];
  })))));
