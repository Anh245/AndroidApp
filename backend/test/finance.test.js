import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {randomUUID} from 'node:crypto';
import {PGlite} from '@electric-sql/pglite';
import {nextOccurrence,reportCsv} from '../src/modules/finance/finance.service.js';

test('calendar recurrence preserves anchors across leap years and month boundaries',()=>{
 assert.equal(nextOccurrence('2026-12-31','daily',31),'2027-01-01');
 assert.equal(nextOccurrence('2028-02-28','daily',28),'2028-02-29');
 assert.equal(nextOccurrence('2026-12-28','weekly',28),'2027-01-04');
 assert.equal(nextOccurrence('2026-01-30','monthly',30),'2026-02-28');
 assert.equal(nextOccurrence('2026-02-28','monthly',30),'2026-03-30');
});
test('CSV preserves Vietnamese, delimiters and newlines while neutralizing formulas',()=>{
 const csv=reportCsv({items:[{occurredOn:'2026-11-08',kind:'expense',categoryName:'Ăn, uống',walletName:'Ví "A"',amount:'65000',paymentMethod:'cash',note:' \t=SUM(1,2)\nDòng hai'}]});
 assert.equal(csv.charCodeAt(0),0xFEFF);
 assert.ok(csv.includes('"Ăn, uống"'));
 assert.ok(csv.includes('"Ví ""A"""'));
 assert.ok(csv.includes('"\' \t=SUM(1,2)\nDòng hai"'));
 assert.ok(csv.endsWith('\r\n'));
});
test('additive migration preserves legacy transactions and enforces wallet ownership in PostgreSQL',async()=>{
 const engine=new PGlite();
 try {
  for(const name of ['001_initial.sql','002_refresh_jwt_sessions.sql']) await engine.exec(await readFile(new URL(`../migrations/${name}`,import.meta.url),'utf8'));
  const a=randomUUID(),b=randomUUID(),cat=randomUUID(),id=randomUUID(),wallet=randomUUID();
  await engine.query('INSERT INTO users(id,name,email,password_hash) VALUES($1,$2,$3,$4),($5,$6,$7,$8)',[a,'Alice','a@example.test','unused',b,'Bob','b@example.test','unused']);
  await engine.query('INSERT INTO categories(id,user_id,name,kind) VALUES($1,$2,$3,$4)',[cat,a,'Ăn uống','expense']);
  await engine.query('INSERT INTO transactions(id,user_id,category_id,kind,amount,occurred_on,note) VALUES($1,$2,$3,$4,$5,$6,$7)',[id,a,cat,'expense',123456,'2026-10-01','Dữ liệu cũ']);
  await engine.exec(await readFile(new URL('../migrations/003_wallets_recurring.sql',import.meta.url),'utf8'));
  const result=await engine.query('SELECT amount::text,note,wallet_id FROM transactions WHERE id=$1',[id]);
  assert.deepEqual(result.rows,[{amount:'123456',note:'Dữ liệu cũ',wallet_id:null}]);
  await engine.query('INSERT INTO wallets(id,user_id,name,type) VALUES($1,$2,$3,$4)',[wallet,b,'Ví riêng','cash']);
  await assert.rejects(engine.query('UPDATE transactions SET wallet_id=$1 WHERE id=$2',[wallet,id]),e=>e.code==='23503');
 } finally { await engine.close(); }
});
