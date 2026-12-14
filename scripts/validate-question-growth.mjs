#!/usr/bin/env node
// Check new content before any append to the playable bank; emit safe registry DML for the append.
import { readFileSync as read } from "node:fs";
const [oldPath,newPath,basePath='duel-deck-v5.json']=process.argv.slice(2);
if(!oldPath||!newPath)throw Error("Usage: node scripts/validate-question-growth.mjs OLD.json NEXT.json [duel-deck-v5.json]");
const a=JSON.parse(read(oldPath,'utf8')),b=JSON.parse(read(newPath,'utf8')),core=JSON.parse(read(basePath,'utf8')).questions;
const canonical=s=>String(s).normalize('NFKC').toLowerCase().replace(/[\p{M}]/gu,'').replace(/[״"'׳’`]/g,'').replace(/[.,!?()]/g,'').replace(/[-־]/g,' ').replace(/\s+/g,' ').trim();
const hard=(ok,msg)=>{if(!ok)throw Error(msg)};
hard(Array.isArray(a.questions)&&Array.isArray(b.questions)&&core.length===223,'Invalid source or v5 base changed');
hard(Number.isSafeInteger(b.revision)&&Number.isSafeInteger(a.revision)&&b.revision===a.revision+1,'Revision must increase by one');
hard(b.questions.length>a.questions.length&&b.questions.length<=4977,'Must append new questions; 4977 community limit');
a.questions.forEach((q,i)=>hard(JSON.stringify(q)===JSON.stringify(b.questions[i]),'Existing question changed/index shifted: '+i));
const families=new Set(['אוכל','טבע','עולם','מדע','ספורט','מוזיקה','תרבות','בית','טכנולוגיה','חיים','תחבורה']);
const used=new Set(core.map(q=>canonical(q.t)));
let answers=0;
for(const [i,q] of b.questions.entries()){
 hard(typeof q.prompt==='string'&&canonical(q.prompt)&&q.prompt.length<=145&&!used.has(canonical(q.prompt)),'Empty or duplicate title at '+i);
 hard(!/מתחיל(?:ה|ים|ות)? באות|מילה ששומעים במעגל שיחה|דבר שאומרים במכינה/.test(q.prompt),'Overused, vague or letter-based prompt: '+q.prompt);
 hard(families.has(q.family),'Unknown topic: '+q.family);
 hard(Array.isArray(q.answers)&&q.answers.length>=8&&q.answers.length<=100,'Need at least 8 graded answers: '+q.prompt);
 hard(q.answers.some(row=>[0,1].includes(row?.[1])),'Missing explicitly obvious candidate: '+q.prompt);
 const seen=new Map();
 for(const row of q.answers){
  hard(Array.isArray(row)&&Number.isInteger(row[1])&&row[1]>=0&&row[1]<=5,'Incorrect grade: '+q.prompt);
  for(const form of [row[0],...row.slice(2)]){
   hard(typeof form==='string'&&form.length<=60&&canonical(form),'Empty or oversized answer: '+q.prompt);
   const key=canonical(form);
   hard(!seen.has(key)||seen.get(key)===row[0],'Alias collides: '+q.prompt+' / '+form);seen.set(key,row[0]);
  }
 }
 used.add(canonical(q.prompt));
 if(i>=a.questions.length)answers+=q.answers.length;
}
const rows=b.questions.slice(a.questions.length).map((q,i)=>'('+(core.length+a.questions.length+i+1)+", '"+q.family+"')");
console.log(JSON.stringify({version:b.revision,newPrompts:rows.length,newCanonicalAnswers:answers,communityCount:b.questions.length,overallCount:used.size,registrySql:'insert into tsafrir_private.duel_question_registry_v6(question_id,family) values\n'+rows.join(',\n')+'\non conflict(question_id) do nothing;'},null,2));
