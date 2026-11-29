import { randomUUID } from "node:crypto";
import { ApiError } from "../../validation.js";

export function todayVN() {
  return new Intl.DateTimeFormat("en-CA", {timeZone:"Asia/Ho_Chi_Minh",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
}
export async function assertWallet(prisma, userId, walletId) {
  if (walletId == null) return;
  const rows = await prisma.$queryRaw`SELECT id FROM wallets WHERE id=${walletId}::uuid AND user_id=${userId}::uuid`;
  if (!rows.length) throw new ApiError(400,"Ví không hợp lệ hoặc không thuộc tài khoản.");
}
export async function wallets(prisma, userId) {
  const today=todayVN();
  return prisma.$queryRaw`
    SELECT w.id,w.name,w.type,w.opening_balance::text AS "openingBalance",
      (w.opening_balance
        + COALESCE((SELECT sum(CASE WHEN t.kind='income' THEN t.amount ELSE -t.amount END)
          FROM transactions t WHERE t.wallet_id=w.id AND t.user_id=w.user_id AND t.occurred_on<=${today}::date),0)
        + COALESCE((SELECT sum(x.amount) FROM transfers x WHERE x.to_wallet_id=w.id AND x.occurred_on<=${today}::date),0)
        - COALESCE((SELECT sum(x.amount) FROM transfers x WHERE x.from_wallet_id=w.id AND x.occurred_on<=${today}::date),0))::text AS balance
    FROM wallets w WHERE w.user_id=${userId}::uuid ORDER BY w.created_at,w.id`;
}
export async function saveWallet(prisma,userId,body,id=null) {
  if(id) {
    const rows=await prisma.$queryRaw`UPDATE wallets SET name=${body.name},type=${body.type},opening_balance=${body.openingBalance}
      WHERE id=${id}::uuid AND user_id=${userId}::uuid RETURNING id`;
    if(!rows.length) throw new ApiError(404,"Không tìm thấy ví.");
    return rows[0];
  }
  const walletId=randomUUID();
  await prisma.$executeRaw`INSERT INTO wallets(id,user_id,name,type,opening_balance)
    VALUES(${walletId}::uuid,${userId}::uuid,${body.name},${body.type},${body.openingBalance})`;
  return {id:walletId};
}
export async function deleteWallet(prisma,userId,id) {
  const n=await prisma.$executeRaw`DELETE FROM wallets WHERE id=${id}::uuid AND user_id=${userId}::uuid`;
  if(!n) throw new ApiError(404,"Không tìm thấy ví.");
}
export async function transfers(prisma,userId) {
  return prisma.$queryRaw`SELECT t.id,t.from_wallet_id AS "fromWalletId",t.to_wallet_id AS "toWalletId",
    f.name AS "fromName",w.name AS "toName",t.amount::text AS amount,to_char(t.occurred_on,'YYYY-MM-DD') AS "occurredOn",t.note
    FROM transfers t JOIN wallets f ON f.id=t.from_wallet_id JOIN wallets w ON w.id=t.to_wallet_id
    WHERE t.user_id=${userId}::uuid ORDER BY t.occurred_on DESC,t.created_at DESC,t.id DESC LIMIT 100`;
}
export async function createTransfer(prisma,userId,body) {
  await assertWallet(prisma,userId,body.fromWalletId);
  await assertWallet(prisma,userId,body.toWalletId);
  const id=randomUUID();
  await prisma.$executeRaw`INSERT INTO transfers(id,user_id,from_wallet_id,to_wallet_id,amount,occurred_on,note)
    VALUES(${id}::uuid,${userId}::uuid,${body.fromWalletId}::uuid,${body.toWalletId}::uuid,${body.amount},${body.occurredOn}::date,${body.note})`;
  return {id};
}
export async function deleteTransfer(prisma,userId,id) {
  const n=await prisma.$executeRaw`DELETE FROM transfers WHERE id=${id}::uuid AND user_id=${userId}::uuid`;
  if(!n) throw new ApiError(404,"Không tìm thấy chuyển tiền.");
}
export async function recurring(prisma,userId) {
  return prisma.$queryRaw`SELECT r.id,r.category_id AS "categoryId",r.wallet_id AS "walletId",r.kind,r.amount::text AS amount,
    r.note,r.payment_method AS "paymentMethod",r.frequency,to_char(r.next_on,'YYYY-MM-DD') AS "nextOn",
    to_char(r.end_on,'YYYY-MM-DD') AS "endOn",r.enabled,c.name AS "categoryName",w.name AS "walletName"
    FROM recurring_transactions r JOIN categories c ON c.id=r.category_id LEFT JOIN wallets w ON w.id=r.wallet_id
    WHERE r.user_id=${userId}::uuid ORDER BY r.enabled DESC,r.next_on,r.id`;
}
export async function createRecurring(prisma,userId,body) {
  await assertWallet(prisma,userId,body.walletId);
  const cats=await prisma.$queryRaw`SELECT id FROM categories WHERE id=${body.categoryId}::uuid AND user_id=${userId}::uuid AND kind=${body.kind}`;
  if(!cats.length) throw new ApiError(400,"Danh mục không hợp lệ hoặc không cùng loại thu/chi.");
  const id=randomUUID(),anchor=Number(body.nextOn.slice(8,10));
  await prisma.$executeRaw`INSERT INTO recurring_transactions(id,user_id,category_id,wallet_id,kind,amount,note,payment_method,frequency,next_on,anchor_day,end_on)
    VALUES(${id}::uuid,${userId}::uuid,${body.categoryId}::uuid,${body.walletId??null}::uuid,${body.kind},${body.amount},${body.note},${body.paymentMethod},${body.frequency},${body.nextOn}::date,${anchor},${body.endOn}::date)`;
  return {id};
}
export async function updateRecurring(prisma,userId,id,body) {
  const owned=await prisma.$queryRaw`SELECT id FROM recurring_transactions WHERE id=${id}::uuid AND user_id=${userId}::uuid`;
  if(!owned.length) throw new ApiError(404,"Không tìm thấy lịch định kỳ.");
  await assertWallet(prisma,userId,body.walletId);
  const cats=await prisma.$queryRaw`SELECT id FROM categories WHERE id=${body.categoryId}::uuid AND user_id=${userId}::uuid AND kind=${body.kind}`;
  if(!cats.length) throw new ApiError(400,"Danh mục không hợp lệ hoặc không cùng loại thu/chi.");
  const rows=await prisma.$queryRaw`UPDATE recurring_transactions SET category_id=${body.categoryId}::uuid,wallet_id=${body.walletId??null}::uuid,
    kind=${body.kind},amount=${body.amount},note=${body.note},payment_method=${body.paymentMethod},frequency=${body.frequency},
    next_on=${body.nextOn}::date,anchor_day=${Number(body.nextOn.slice(8,10))},end_on=${body.endOn}::date
    WHERE id=${id}::uuid AND user_id=${userId}::uuid RETURNING id`;
  if(!rows.length) throw new ApiError(404,"Không tìm thấy lịch định kỳ.");
  return rows[0];
}
export async function setRecurring(prisma,userId,id,enabled) {
  const rows=await prisma.$queryRaw`UPDATE recurring_transactions SET enabled=${enabled}
    WHERE id=${id}::uuid AND user_id=${userId}::uuid RETURNING id`;
  if(!rows.length) throw new ApiError(404,"Không tìm thấy lịch định kỳ.");
  return rows[0];
}
export async function deleteRecurring(prisma,userId,id) {
  const n=await prisma.$executeRaw`DELETE FROM recurring_transactions WHERE id=${id}::uuid AND user_id=${userId}::uuid`;
  if(!n) throw new ApiError(404,"Không tìm thấy lịch định kỳ.");
}
export function nextOccurrence(day,frequency,anchor) {
  const d=new Date(`${day}T00:00:00Z`);
  if(frequency==='monthly') {
    const y=d.getUTCFullYear(),m=d.getUTCMonth()+1;
    return new Date(Date.UTC(y,m,Math.min(anchor,new Date(Date.UTC(y,m+1,0)).getUTCDate()))).toISOString().slice(0,10);
  }
  d.setUTCDate(d.getUTCDate()+(frequency==='weekly'?7:1));
  return d.toISOString().slice(0,10);
}
// Row locks plus a separate immutable occurrence key prevent duplicates across
// worker processes/retries, including when generated transactions are edited/deleted.
export async function runDue(prisma,userId=null,asOf=todayVN()) {
  const rules=userId
    ? await prisma.$queryRaw`SELECT id FROM recurring_transactions WHERE enabled AND next_on<=${asOf}::date AND user_id=${userId}::uuid ORDER BY next_on,id LIMIT 100`
    : await prisma.$queryRaw`SELECT id FROM recurring_transactions WHERE enabled AND next_on<=${asOf}::date ORDER BY next_on,id LIMIT 100`;
  let created=0;
  for(const {id} of rules) {
    created+=await prisma.$transaction(async tx=>{
      const rows=await tx.$queryRaw`SELECT *,to_char(next_on,'YYYY-MM-DD') AS day,to_char(end_on,'YYYY-MM-DD') AS ending
        FROM recurring_transactions WHERE id=${id}::uuid AND enabled FOR UPDATE SKIP LOCKED`;
      if(!rows.length) return 0;
      const r=rows[0]; let day=r.day,n=0,steps=0;
      while(day<=asOf && (!r.ending||day<=r.ending) && steps++<100) {
        const claimed=await tx.$queryRaw`INSERT INTO recurring_occurrences(recurring_id,scheduled_on)
          VALUES(${id}::uuid,${day}::date) ON CONFLICT DO NOTHING RETURNING recurring_id`;
        if(claimed.length) {
          const tid=randomUUID();
          await tx.$executeRaw`INSERT INTO transactions(id,user_id,category_id,wallet_id,kind,amount,occurred_on,note,payment_method)
            VALUES(${tid}::uuid,${r.user_id}::uuid,${r.category_id}::uuid,${r.wallet_id}::uuid,${r.kind},${r.amount},${day}::date,${r.note},${r.payment_method})`;
          await tx.$executeRaw`UPDATE recurring_occurrences SET transaction_id=${tid}::uuid WHERE recurring_id=${id}::uuid AND scheduled_on=${day}::date`;
          n++;
        }
        day=nextOccurrence(day,r.frequency,r.anchor_day);
      }
      await tx.$executeRaw`UPDATE recurring_transactions SET next_on=${day}::date,
        enabled=${!r.ending || day<=r.ending} WHERE id=${id}::uuid`;
      return n;
    },{timeout:30000});
  }
  return {created};
}

async function rangeRows(prisma,userId,from,to) {
  return prisma.$queryRaw`SELECT t.id,t.kind,t.amount::text AS amount,to_char(t.occurred_on,'YYYY-MM-DD') AS "occurredOn",
    t.note,t.payment_method AS "paymentMethod",c.name AS "categoryName",c.color,w.name AS "walletName"
    FROM transactions t JOIN categories c ON c.id=t.category_id LEFT JOIN wallets w ON w.id=t.wallet_id
    WHERE t.user_id=${userId}::uuid AND t.occurred_on>=${from}::date AND t.occurred_on<=${to}::date
    ORDER BY t.occurred_on DESC,t.created_at DESC,t.id DESC`;
}
function totals(rows) {
  let income=0n,expense=0n;
  for(const r of rows) { if(r.kind==='income') income+=BigInt(r.amount); else expense+=BigInt(r.amount); }
  return {income:String(income),expense:String(expense),balance:String(income-expense),count:rows.length};
}
export async function rangeReport(prisma,userId,{from,to}) {
  const span=(new Date(to)-new Date(from))/86400000+1;
  const previousTo=new Date(new Date(from).valueOf()-86400000).toISOString().slice(0,10);
  const previousFrom=new Date(new Date(from).valueOf()-span*86400000).toISOString().slice(0,10);
  const [rows,previousRows]=await prisma.$transaction(tx=>Promise.all([
    rangeRows(tx,userId,from,to),rangeRows(tx,userId,previousFrom,previousTo)
  ]),{isolationLevel:'RepeatableRead'});
  const groups=new Map();
  for(const r of rows.filter(r=>r.kind==='expense')) {
    const key=r.categoryName;
    const old=groups.get(key)??{name:key,color:r.color,amount:0n};
    old.amount+=BigInt(r.amount);groups.set(key,old);
  }
  return {from,to,...totals(rows),previous:{from:previousFrom,to:previousTo,...totals(previousRows)},
    byCategory:[...groups.values()].sort((a,b)=>a.amount>b.amount?-1:a.amount<b.amount?1:0).map(r=>({...r,amount:String(r.amount)})),items:rows};
}
function csvCell(value) {
  let text=String(value??'');
  // Spreadsheets must not interpret user-provided notes/names as formulas.
  if(/^[\s\u0000-\u001f]*[=+@-]/u.test(text)) text="'"+text;
  return '"'+text.replaceAll('"','""')+'"';
}
export function reportCsv(report) {
  const rows=[['Ngày','Loại','Danh mục','Ví','Số tiền (VND)','Phương thức','Ghi chú'],
    ...report.items.map(r=>[r.occurredOn,r.kind==='income'?'Thu':'Chi',r.categoryName,r.walletName??'Chưa gán ví',r.amount,r.paymentMethod,r.note])];
  return '\uFEFF'+rows.map(row=>row.map(csvCell).join(',')).join('\r\n')+'\r\n';
}
