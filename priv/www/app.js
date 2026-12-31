'use strict';
// Everything shown is set as text, never as markup: reports hold words from strangers' pages.
const $=i=>document.getElementById(i),all=s=>[...document.querySelectorAll(s)];
let me=null,code=null,shown=null,timer=null,turn=0;
const el=(t,x,c)=>{const e=document.createElement(t);if(x!==undefined&&x!==null)e.textContent=x;if(c)e.className=c;return e};
const say=(t,ok)=>{$('msg').textContent=t||'';$('msg').className='wrap'+(ok?' ok':'')};
async function api(path,body){
 let r;try{r=await fetch('/api/'+path,body===undefined?{}:{method:'POST',headers:{'x-research':'1','content-type':'application/json'},body:JSON.stringify(body)})}
 catch{throw new Error('The service could not be reached. Check your connection and try again.')}
 if(r.ok)return r;
 const j=await r.json().catch(()=>({})),e=new Error((j.errors||[SAY[j.error]||j.error||'Something went wrong ('+r.status+')']).join('\n'));e.code=r.status;throw e}
const SAY={not_found:'This is not here, or it is not yours.',not_now:'That cannot be done at this moment. The page shows how it stands now.',internal:'The service had a fault. Try again; if it stays, tell the administrator.'};
const get=async p=>(await api(p)).json();
const day=s=>s?new Date(s*1000).toLocaleDateString(undefined,{day:'numeric',month:'short',year:'numeric'}):'';
const link=(t,h)=>{const a=el('a',t);a.href=h;return a};
const row=cs=>{const tr=el('tr');cs.forEach(c=>{const td=c instanceof Node?el('td'):el('td',c,typeof c==='number'?'n':'');if(c instanceof Node)td.append(c);tr.append(td)});return tr};

// -- which view
const STATUS={queued:'Waiting its turn',planning:'Planning',collecting:'Searching',ranking:'Grading what was found',following:'Following references',reading:'Reading papers',enriching:'Reading sites',reporting:'Writing the report',waiting:'Waiting to look again',done:'Done',needs_review:'Done, needs a look',stopped:'Stopped',failed:'Failed'};
const FINAL=['done','needs_review','stopped','failed'];
const status=j=>(STATUS[j.status]||j.status.replace('_',' '))+(j.paused?', paused':'')+(j.every&&j.due&&!j.paused&&j.status==='waiting'?', next '+day(j.due):'');
function enter(u){me=u;$('nav-out').hidden=!!u;$('nav-in').hidden=!u;$('nav-people').hidden=!u||u.role!=='admin';all('.adm').forEach(e=>e.hidden=!u||u.role!=='admin');
 if(!u)return;$('nav-account').textContent=u.name;const L=u.limits,f=$('f-new');
 if(L){f.read.max=L.read;f.max_records.max=L.max_records;f.max_requests.max=L.max_requests;const h=f.every.querySelector('[value="6h"]');if(h)h.remove();
  $('allowance').textContent=`Your account can have ${L.active} jobs at work at once and begin ${L.per_day} a day. Research that looks again needs an end date within ${L.watch_days} days.`}
 else $('allowance').textContent='';}
async function go(){
 clearTimeout(timer);const mine=++turn,h=location.hash.slice(1);let [v,id]=h.split('/');
 if(h.startsWith('link=')){code=h.slice(5);history.replaceState(null,'','#link');v='link'}
 if(v==='link'&&!code)v='signin';
 const part=['how','fvllmp','quanterall','main'].includes(v)?v:null;
 if(part==='main'){$('main').focus();return}
 if(!v)v=me?'jobs':'home';if(part)v='home';
 if(['jobs','new','job','people','account'].includes(v)&&!me)v='signin';
 if(v==='signin'&&me)v='jobs';if(v==='people'&&me.role!=='admin')v='jobs';
 if(!document.querySelector(`[data-view="${v}"]`))v='home';
 all('[data-view]').forEach(e=>e.hidden=e.dataset.view!==v);
 all('nav a').forEach(a=>a.getAttribute('href')==='#'+v?a.setAttribute('aria-current','page'):a.removeAttribute('aria-current'));
 if(part)$(part).scrollIntoView();else scrollTo(0,0);
 const load={jobs,job:()=>job(id),people,account}[v];
 if(load){try{await load()}catch(e){fault(e)}if(mine===turn&&['jobs','job'].includes(v))again(mine,load)}}
function again(mine,load){timer=setTimeout(async()=>{if(!document.hidden)try{await load()}catch(e){fault(e)}if(mine===turn)again(mine,load)},5000)}
function fault(e){if(e.code===401&&me){enter(null);location.hash='#signin';say('You have been signed out. Sign in again to go on.')}else say(e.message)}
function form(id,f){$(id).onsubmit=async e=>{e.preventDefault();const b=e.target.querySelector('button:not([type=button])');b.disabled=true;say();try{await f(e.target)}catch(x){me?fault(x):say(x.message)}b.disabled=false}}
const open=async(p,b,f)=>{enter(await(await api(p,b)).json());f.reset();location.hash='#jobs'};

// -- signing in
form('f-signin',f=>open('login',{name:f.elements.name.value.trim(),password:f.password.value},f));
form('f-token',f=>open('login',{token:f.token.value.trim()},f));
form('f-accept',async f=>{if(f.password.value!==f.again.value)throw new Error('The two passwords are not the same.');await open('accept',{code,password:f.password.value},f);code=null});
form('f-password',async f=>{enter(await(await api('password',{old:f.old.value,new:f.new.value})).json());f.reset();say('Your password is changed, and other sessions are signed out.',true)});
$('signout').onclick=async()=>{try{await api('logout',{})}catch(e){say(e.message);return}enter(null);shown=null;$('jobs').replaceChildren();$('report').replaceChildren();say();location.hash='#home'};
function account(){$('whoami').textContent=me.account?`You are signed in as ${me.name}${me.role==='admin'?', an administrator':''}.`:'You are signed in with the service’s token.';$('f-password').hidden=!me.account}

// -- research
async function jobs(){const js=(await get('jobs')).jobs;$('none').hidden=js.length>0;$('jobs-box').hidden=!js.length;
 $('jobs').replaceChildren(...js.map(j=>row([link(j.topic,'#job/'+j.id),status(j),j.records||0,...(me.role==='admin'?[j.owner||'operator']:[]),day(j.created)])))}
async function job(id){const j=await get('jobs/'+encodeURIComponent(id)),fin=j.status==='waiting'||FINAL.includes(j.status),at='jobs/'+j.id+'/';
 $('title').textContent=j.topic;$('state').textContent=`${status(j)} · ${j.records||0} records · begun ${day(j.created)}`+(j.every?` · round ${j.round||1}`:'');
 const act=[],b=(t,w)=>{const x=el('button',t);x.type='button';x.onclick=async()=>{x.disabled=true;say();try{await api(at+w,{});await job(id)}catch(e){fault(e)}x.disabled=false};act.push(x)};
 const d=(t,f,c)=>{const a=link(t,'/api/'+at+f);a.className='btn'+(c?' main':'');a.download=j.id+'-'+f;act.push(a)};
 if(fin){if(j.level==='study'){d('Download PDF','paper.pdf',1);d('LaTeX','paper.tex')}d('Report as text','report.md');d('Records (CSV)','records.csv');d('Records (JSON)','records.json')}
 if(j.status==='waiting')b('Look again now','run');
 if(['collecting','following','reading','enriching','waiting'].includes(j.status))j.paused?b('Resume','resume'):b('Pause','pause');
 if(!FINAL.includes(j.status)&&j.status!=='reporting')b(j.status==='waiting'?'Stop looking':'Stop and report','stop');
 if(FINAL.includes(j.status)&&!j.every){if(j.level==='study')b('Check the report','check');
  const x=el('button','Write the report again');x.type='button';x.onclick=async()=>{if(!confirm('Write this report again? The new text replaces the one here, with any corrections made by hand. The old one is kept on the server.'))return;try{await api(at+'rewrite',{});shown=null;await job(id)}catch(e){fault(e)}};act.push(x)}
 if(me.role==='admin')d('History','history.md');
 // left alone while nothing changed, so that a focused button is not taken away
 const key=JSON.stringify([j.id,j.status,j.paused,j.round,j.review]);if($('act').dataset.key!==key){$('act').dataset.key=key;$('act').replaceChildren(...act);
  const u=el('ul');(j.review||[]).forEach(x=>u.append(el('li',x)));$('found').replaceChildren(...(fin&&(j.review||[]).length?[el('p','The last check of the report found:'),u]:[]))}
 $('units').replaceChildren(...(j.units||[]).map(u=>row([u.db||u.source.replace('rse_src_',''),u.label,u.requests,u.records,u.failed+(Object.keys(u.errors||{}).length?' ('+Object.keys(u.errors).join(', ')+')':'')])));
 const now=fin?j.id+j.status+(j.round||''):null;if(now===shown&&now)return;shown=now;$('report').hidden=true;$('report').replaceChildren();if(!fin)return;
 const t=async f=>{try{return await(await api(at+f)).text()}catch{return ''}};
 const text=(j.every?await t('updates.md')+'\n\n':'')+await t('report.md');if(shown===now&&text.trim()){$('report').replaceChildren(...marked(text));$('report').hidden=false}}

// Markdown as our reports use it: headings, lists, tables, bold, links
function inline(e,s){const re=/\*\*([^*]+)\*\*|(?<![\w*])\*([^*\s][^*]*)\*(?![\w*])|\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)|<?(https?:\/\/[^\s<>)|]+)>?/g;let i=0,m;
 while((m=re.exec(s))){e.append(s.slice(i,m.index));if(m[1])e.append(el('b',m[1]));else if(m[2])e.append(el('em',m[2]));else{const u=m[4]||m[5].replace(/[.,;]+$/,''),a=link(m[3]||u,u);a.rel='noopener noreferrer';a.target='_blank';e.append(a);if(!m[4])re.lastIndex=m.index+m[0].indexOf(u)+u.length+(m[0].endsWith('>')?1:0)}i=re.lastIndex}
 e.append(s.slice(i).replace(/\\([|*_\\[\]])/g,'$1'));return e}
function marked(t){const out=[],L=t.split('\n');let ul=null;
 for(let i=0;i<L.length;i++){const l=L[i],h=/^(#{1,4}) (.*)/.exec(l);
  if(/^- /.test(l)){if(!ul)out.push(ul=el('ul'));ul.append(inline(el('li'),l.slice(2)));continue}ul=null;
  if(h)out.push(inline(el('h'+Math.min(4,h[1].length+(h[1].length>1?0:1))),h[2]));
  else if(l.startsWith('|')&&/^\|[ :|-]+\|\s*$/.test(L[i+1]||'')){const cells=x=>x.trim().slice(1,-1).split(/(?<!\\)\|/),tb=el('table'),hd=el('tr'),box=el('div',null,'scroll');cells(l).forEach(c=>hd.append(inline(el('th'),c.trim())));const th=el('thead'),bd=el('tbody');th.append(hd);
   for(i+=2;i<L.length&&L[i].startsWith('|');i++){const tr=el('tr');cells(L[i]).forEach(c=>tr.append(inline(el('td'),c.trim())));bd.append(tr)}i--;tb.append(th,bd);box.append(tb);out.push(box)}
  else if(l.trim())out.push(inline(el('p'),l))}
 return out}

const F=$('f-new');
F.onchange=()=>{const s=F.level.value==='study';F.querySelectorAll('.study').forEach(e=>e.hidden=!s);F.querySelectorAll('.survey').forEach(e=>e.hidden=s)};
form('f-new',async f=>{const s=f.level.value==='study',d={};for(const [k,raw] of new FormData(f)){const v=raw.trim();if(!v)continue;
  if((s?['kind','area','fields','sort']:['read','authors','own_title','own_text']).includes(k)||k==='until'&&!f.every.value)continue;
  d[k]=k==='start_from'?[...new Set(v.match(/https?:\/\/[^\s|,;<>)\]]+|10\.\d{4,9}\/[^\s|,;<>]+|\b\d{4}\.\d{4,5}\b/g)||[v])]:k.startsWith('max_')||k==='read'?+v:['queries','fields','authors'].includes(k)?v.split(',').map(x=>x.trim()).filter(Boolean):v}
 if(d.own_title&&d.own_text)d.own=[{title:d.own_title,text:d.own_text}];delete d.own_title;delete d.own_text;
 const {id}=await(await api('jobs',d)).json();f.reset();F.onchange();location.hash='#job/'+id});

// -- people
async function people(){const {users}=await get('users');$('users').replaceChildren(...users.map(u=>{const box=el('div',null,'acts'),b=(t,f)=>{const x=el('button',t);x.type='button';x.onclick=async()=>{x.disabled=true;say();try{await f();await people()}catch(e){fault(e)}x.disabled=false};box.append(x)};
  const set=w=>()=>api(`users/${u.id}/${w}`,{});
  if(!u.id)b('Withdraw',()=>api('links/withdraw',{name:u.name}));
  else{if(!u.disabled)b('New password link',async()=>made(u.name,await(await api('links',{name:u.name})).json()));
   if(u.name!==me.name){b(u.disabled?'Let in again':'Shut out',set(u.disabled?'enable':'disable'));b(u.role==='admin'?'Make a user':'Make administrator',set(u.role==='admin'?'user':'admin'));
    b('Remove',async()=>{if(confirm(`Remove the account ${u.name}? Its research stays, and only administrators will see it.`))await set('remove')()})}}
  return row([u.name,u.id?(u.role==='admin'?'Administrator':'User')+(u.disabled?', shut out':''):(u.link==='reset'?'New password':'Invitation')+' open until '+day(u.expires),u.id?day(u.last)||'Never':'',box])}))}
function made(name,j){$('made-name').textContent=name;$('made-link').value=location.origin+'/#link='+j.code;$('made').hidden=false}
form('f-invite',async f=>{const n=f.elements.name.value.trim();made(n.toLowerCase(),await(await api('users',{name:n,role:f.role.value})).json());f.reset();await people()});
$('copy').onclick=async()=>{const i=$('made-link');i.select();try{await navigator.clipboard.writeText(i.value)}catch{document.execCommand('copy')}say('Link copied.',true)};

addEventListener('hashchange',()=>{if(!$('msg').classList.contains('ok')&&location.hash!=='#signin')say();$('made').hidden=true;$('made-link').value='';go()});
(async()=>{try{enter(await get('me'))}catch(e){enter(null);if(e.code!==401)say(e.message)}
 try{$('by-token').hidden=!(await get('service')).token_login}catch{}go()})();
