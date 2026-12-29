// Produces a reviewed copy. Never writes to the source database.
const {DatabaseSync}=require('node:sqlite');
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const [source,destination,planPath]=process.argv.slice(2);
if(!source||!destination||!planPath)throw Error('source, new destination and approved JSON plan required');
if(fs.existsSync(destination))throw Error('Destination already exists');
const plan=JSON.parse(fs.readFileSync(planPath,'utf8'));
const original=new DatabaseSync(source,{readOnly:true});
original.exec("VACUUM INTO '"+path.resolve(destination).replaceAll("'","''")+"'");
original.close();
const db=new DatabaseSync(destination);
const quote=s=>'"'+s.replaceAll('"','""')+'"';
const tables=db.prepare("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'").all().map(r=>r.name);
const triggers=db.prepare("SELECT name,sql FROM sqlite_master WHERE type='trigger' ORDER BY name").all();
const refs=tables.flatMap(t=>db.prepare('PRAGMA foreign_key_list('+quote(t)+')').all().filter(r=>['debtors','membership_profiles'].includes(r.table)).map(r=>({table:t,col:r.from})));
const mutable=new Set(['debtors',...refs.map(r=>r.table)]);
const unchanged=()=>JSON.stringify(tables.filter(t=>!mutable.has(t)).map(t=>[t,db.prepare('SELECT * FROM '+quote(t)).all()]));
const money=unchanged();
const balances=()=>db.prepare("SELECT l.debtor_id id,coalesce(sum(b.remaining_minor),0) balance FROM debtor_receivables l JOIN customer_receivable_balances b ON b.id=l.receivable_id GROUP BY l.debtor_id").all();
const before=balances();
const audit=[];
try{
db.exec('PRAGMA foreign_keys=ON; BEGIN IMMEDIATE; PRAGMA defer_foreign_keys=ON');
for(const t of tables.filter(t=>t.endsWith('_requests'))){
 const cols=db.prepare('PRAGMA table_info('+quote(t)+')').all().map(r=>r.name);
 if(cols.includes('status')&&db.prepare('SELECT count(*) n FROM '+quote(t)+" WHERE status IN ('prepared','executing','rejected')").get().n)throw Error('Resolve pending operations in '+t);
}
for(const t of triggers)db.exec('DROP TRIGGER '+quote(t.name));
for(const pair of plan){
 const keep=db.prepare('SELECT * FROM debtors WHERE name=?').get(pair.keep);
 const from=db.prepare('SELECT * FROM debtors WHERE name=?').get(pair.from);
 assert(keep&&from&&keep.id!==from.id,'Both distinct identities required');
 const oldBalance=before.filter(r=>[keep.id,from.id].includes(r.id)).reduce((s,r)=>s+r.balance,0);
 const profiles=db.prepare('SELECT * FROM membership_profiles WHERE person_id IN (?,?)').all(keep.id,from.id);
 assert(profiles.length<=1,'Two profiles require manual review of contact details and membership periods');
 const openings=db.prepare('SELECT * FROM debtor_openings WHERE debtor_id IN (?,?)').all(keep.id,from.id);
 assert(openings.length<=1,'Two opening debts require manual reconciliation');
 const base=db.prepare('SELECT sum(balance_minor) total FROM credit_policy_baselines WHERE debtor_id IN (?,?)').get(keep.id,from.id).total;
 db.prepare('DELETE FROM credit_policy_baselines WHERE debtor_id IN (?,?)').run(keep.id,from.id);
 if(base!==null)db.prepare('INSERT INTO credit_policy_baselines(debtor_id,balance_minor) VALUES(?,?)').run(keep.id,base);
 for(const r of refs.filter(r=>r.table!=='credit_policy_baselines'))db.prepare('UPDATE '+quote(r.table)+' SET '+quote(r.col)+'=? WHERE '+quote(r.col)+'=?').run(keep.id,from.id);
 db.prepare('DELETE FROM debtors WHERE id=?').run(from.id);
 db.prepare('UPDATE debtors SET is_active=? WHERE id=?').run(Math.min(keep.is_active,from.is_active),keep.id);
 assert.equal(balances().find(r=>r.id===keep.id)?.balance??0,oldBalance);
 audit.push({keep,from,balance:oldBalance});
}
for(const t of triggers)db.exec(t.sql);
assert.equal(unchanged(),money,'Financial and historical values changed');
assert.deepEqual(db.prepare('PRAGMA foreign_key_check').all(),[]);
assert.equal(db.prepare('PRAGMA integrity_check').get().integrity_check,'ok');
assert.deepEqual(db.prepare("SELECT name,sql FROM sqlite_master WHERE type='trigger' ORDER BY name").all(),triggers);
db.exec('COMMIT');
fs.writeFileSync(destination+'.merge-audit.json',JSON.stringify({source,at:new Date().toISOString(),merges:audit,financialTablesUnchanged:true},null,2));
console.log(JSON.stringify({destination,merges:audit.map(r=>({from:r.from.name,to:r.keep.name,balance:r.balance})),financialTablesUnchanged:true}));
}catch(e){db.exec('ROLLBACK');throw e}finally{db.close()}
