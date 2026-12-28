import test from 'node:test';
import assert from 'node:assert/strict';
import {parseShortcut} from '../docs/shortcut.mjs';
import {merge} from '../docs/data.mjs';
const fragment=(rows)=>'#fitness1.'+'b'.repeat(32)+'.'+Buffer.from('FIT1\n'+rows).toString('base64');
const line=(d,t='1800',h='141')=>'R|2025-11-20T07:00:00+08:00|'+t+'|'+d+'|'+h;
test('shortcut locale, distance and duration',()=>{
  for(const d of ['5000','5 km','5.0 公里','5,000 m','5 000 米','5.000','5,0 km']) {
    const [r]=parseShortcut(fragment(line(d,'1,800','141 bpm'))).runs;
    assert.equal(r.km,5);
    assert.equal(r.sec,1800);
    assert.equal(r.hr,141);
    assert.equal(r.t,Date.parse('2025-11-19T23:00:00Z'));
  }
  const [r]=parseShortcut(fragment(line('3.2 mi','1800.4',''))).runs;
  assert.equal(r.km,3.2*1.609344);
  assert.equal(r.hr,undefined);
});
test('shortcut duplicate import preserves rich data',()=>{
  const {runs, skipped}=parseShortcut(fragment(line('5000')+'\n'+line('')));
  assert.equal(skipped,1);
  const old=[{...runs[0],heart:[[20,140]]}];
  assert.deepEqual(merge(old,runs),old);
});
test('shortcut rejects invalid, missing, excessive and non-running payloads',()=>{
  for(const input of ['',line('0'),line('42 lightyears'),line('5 km','-1'),line('5000').replace('R|','X|'),Array(13).fill(line('5 km')).join('\n')])
    assert.throws(()=>parseShortcut(fragment(input)));
  assert.throws(()=>parseShortcut('#fitness1.bad'));
});
test('Actions output requires a timestamp, retains fractional metrics and timezone',()=>{
  const values='|1980.123456789|5,125.345 m|155.23456789';
  const missing='R|'+values;
  assert.throws(()=>parseShortcut(fragment(missing)));
  const valid='R|2025-11-22T22:15:19-05:00'+values;
  const result=parseShortcut(fragment(missing+'\n'+valid));
  assert.equal(result.skipped,1);
  assert.equal(result.runs[0].t,Date.parse('2025-11-23T03:15:19Z'));
  assert.equal(result.runs[0].hr,155.23456789);
  assert.equal(result.runs[0].sec,1980.123456789);
  assert.ok(Math.abs(result.runs[0].km-5.125345)<1e-9);
});
