import { Peer } from 'peerjs';
import QRCode from 'qrcode';

const call = (op,value=null,id='') => window.command(JSON.stringify({op,value,id}));
const read = (op,id) => JSON.parse(call(op,null,id));
const connections = new Map();
const alphabet='ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const makeCode=()=>Array.from(crypto.getRandomValues(new Uint8Array(8)),n=>alphabet[n%32]).join('');
const prefix='pollparty-v1-';
let count=3, hosting=false, secret=false, roomCode='', peer, retry;
let connected=false, installPrompt, pendingUpdate;

function showUpdate(){
  el('updates').hidden=!pendingUpdate || !el('game').hidden;
}
if('serviceWorker' in navigator){
  navigator.serviceWorker.register('./sw.js',{updateViaCache:'none'}).then(reg=>{
    const check=()=>{
      if(reg.waiting && navigator.serviceWorker.controller){
        pendingUpdate=reg.waiting;
        showUpdate();
      }
    };
    check();
    reg.onupdatefound=()=>{
      const worker=reg.installing;
      worker.onstatechange=()=>{if(worker.state==='installed')check()};
    };
    document.addEventListener('visibilitychange',()=>{
      if(!document.hidden)reg.update().catch(()=>{});
    });
    el('apply').onclick=()=>{
      navigator.serviceWorker.addEventListener('controllerchange',()=>location.reload(),{once:true});
      pendingUpdate.postMessage('activate');
    };
  }).catch(()=>el('problem').textContent='Offline installation unavailable. Open the secure game link again.');
}
window.addEventListener('beforeinstallprompt',event=>{
  event.preventDefault();
  installPrompt=event;
  el('install').hidden=false;
});
el('install').onclick=async()=>{
  if(installPrompt)await installPrompt.prompt();
  el('install').hidden=true;
  installPrompt=null;
};

function enter(){
  el('home').hidden=true;
  el('game').hidden=false;
  el('updates').hidden=true;
  el('connection').textContent='';
  window.scrollTo(0,0);
}
function button(parent,title,fn,css=''){
  const b=put(parent,'button',title,css);
  b.onclick=fn;
  return b;
}
function move(op,value){
  call(op,value);
  secret=false;
  update();
  window.scrollTo(0,0);
}
function draw(){
  const s=read('host');
  render(s);
  const box=el('controls');
  box.replaceChildren();
  el('slots').hidden=true;
  const action=(title,op,value,css)=>button(box,title,()=>move(op,value),css);
  el('room').hidden=s.stage!=='lobby';
  if(s.stage==='lobby'){
    el('status').textContent='Pick a match';
    const select=put(box,'select','');
    select.setAttribute('aria-label','Rounds');
    for(const n of [3,5,7]){
      const opt=put(select,'option',n+' rounds');
      opt.value=n;
      opt.selected=n===count;
    }
    select.onchange=()=>count=Number(select.value);
    action('Play published polls','start',count).onclick=()=>move('start',count);
    if(s.players.length>=2)button(box,'Poll the family',()=>move('poll',count),'mint');
    for(const [id,name,side,online] of s.players){
      button(box,name+' · '+s.teams[side]+(online?'':' · Offline')+'   ×',()=>{
        if(!confirm('Remove '+name+'?'))return;
        for(const [conn,key] of connections)if(key===id)conn.close();
        move('remove',id);
      },'alt');
    }
    put(box,'small','Use one device for spoken answers or invite phones below. Keep this screen private and awake.');
    return;
  }
  if(s.stage==='poll'){
    put(box,'p',s.players.filter(p=>p[4]).length+' of '+s.players.length+' ballots in');
    action('Play '+s.ready+' ready boards','tally').disabled=!s.ready;
    return;
  }
  if(s.stage==='finish'){
    action('New match','lobby');
    return;
  }
  if(s.stage==='buzz'){
    s.teams.forEach((t,i)=>action(t,'buzz',i,i?'mint':'coral'));
  }else if(s.stage==='choice'){
    action('Play','choose',false);
    action('Pass','choose',true);
  }else if(s.stage==='reveal'){
    action(s.round===s.total?'Final scores':'Next round','next');
    put(box,'small',s.credit+' · '+s.source);
  }else{
    put(box,'p',s.guess||'Wait for a phone or listen for a spoken guess.');
    button(box,secret?'Hide answers':'Judge guess',()=>{secret=!secret;draw()});
    action(s.stage==='steal'?'Steal missed':'Miss / repeat','judge',null,'coral');
  }
  s.answers.forEach(([label,points,raw],i)=>{
    const hit=s.slots[i]?.[2];
    const show=hit||s.stage==='reveal'||secret;
    const line=(i+1)+'    '+(show?label+' · '+points+' pts':'•••••');
    if(secret&&!hit)action(line,'judge',i,'mint');
    else put(box,'div',line+(s.stage==='reveal'?' · '+raw+' '+s.credit.split(' • ')[0]:''),hit?'slot hit':'slot');
  });
}
function update(){
  draw();
  for(const [conn,id] of connections){
    if(conn.open)conn.send(JSON.stringify(read('view',id)));
  }
}
function accept(conn){
  if(connections.size>=40){conn.close();return}
  connections.set(conn,'');
  function drop(){
    const id=connections.get(conn);
    connections.delete(conn);
    if(id){call('offline',null,id);update()}
  }
  conn.on('close',drop);
  conn.on('error',drop);
  conn.on('open',()=>conn.send(JSON.stringify(read('view',''))));
  conn.on('data',raw=>{
    if(!connections.has(conn)||typeof raw!=='string'||raw.length>4096)return;
    let m;
    try{m=JSON.parse(raw)}catch{return}
    if(!m||typeof m!=='object')return;
    let id=connections.get(conn);
    const warn=warning=>conn.send(JSON.stringify({...read('view',id),warning}));
    if(!id){
      const resume=typeof m.token==='string' && !!read('view',m.token).name;
      id=resume?m.token:crypto.randomUUID();
      if(!resume && (typeof m.name!=='string'||![0,1].includes(m.team)||
        !callJoin(id,m.name.trim(),m.team))){
        id='';
        warn('Choose a unique nickname and an open team in the lobby.');
        return;
      }
      if(resume){
        for(const [old,key] of connections)if(key===id){connections.delete(old);old.close()}
        callJoin(id,'',0);
      }
      connections.set(conn,id);
      conn.send(JSON.stringify({token:id}));
    }else if(!window.command(JSON.stringify({op:'submit',id,value:m.value,rev:m.rev}))){
      warn('Turn changed. Check the board.');
      return;
    }
    update();
  });
}
function callJoin(id,name,team){
  return window.command(JSON.stringify({op:'join',id,name,team}));
}
function invite(){
  const panel=el('room');
  panel.replaceChildren();
  put(panel,'p','Connecting to the room service…');
  roomCode=makeCode();
  peer=new Peer(prefix+roomCode,{secure:true});
  peer.on('connection',accept);
  peer.on('open',()=>{
    panel.replaceChildren();
    put(panel,'small','Join with this code');
    put(panel,'p','');
    put(panel,'strong',roomCode);
    const url=new URL('./',location.href);
    url.hash=roomCode;
    const qr=put(panel,'canvas','');
    qr.id='qr';
    QRCode.toCanvas(qr,url.href,{width:200});
    button(panel,'Copy room link',async e=>{
      try{await navigator.clipboard.writeText(url.href);e.target.textContent='Link copied'}
      catch{put(panel,'p',url.href)}
    });
  });
  peer.on('disconnected',()=>{if(!peer.destroyed)peer.reconnect()});
  peer.on('error',err=>{
    if(err.type==='peer-unavailable'||err.type==='webrtc')return;
    panel.replaceChildren();
    put(panel,'p','Couldn’t open the room. Check your internet or play out loud.');
    button(panel,'Retry',()=>{peer.destroy();invite()});
  });
}
function join(code){
  if(!/^[A-HJ-NP-Z2-9]{8}$/.test(code)){
    el('problem').textContent='Enter the eight characters on the host screen.';
    return;
  }
  history.replaceState(null,'','#'+code);
  enter();
  let channel;
  function retryJoin(){
    if(retry)return;
    connected=false;
    el('controls').inert=true;
    el('connection').textContent='Looking for the host… Check the code and Wi-Fi.';
    retry=setTimeout(()=>{retry=null;link()},2500);
  }
  function link(){
    if(peer.disconnected){peer.reconnect();return}
    channel=peer.connect(prefix+code,{reliable:true,serialization:'json'});
    const current=channel;
    const timer=setTimeout(()=>{if(!current.open)current.close();if(!current.open&&channel===current)retryJoin()},12000);
    current.on('open',()=>{
      clearTimeout(timer);
      if(current!==channel){current.close();return}
      clearTimeout(retry);retry=null;
      connected=true;
      socket={readyState:1,send:data=>current.send(data)};
      el('connection').textContent='';
      el('controls').inert=false;
      if(token)send({token});
    });
    current.on('data',raw=>{
      if(channel!==current||typeof raw!=='string')return;
      const data=JSON.parse(raw);
      if(data.token){
        token=data.token;
        try{sessionStorage.setItem(key,token)}catch{}
      }else if(!token||data.name||data.warning){
        if(!data.name){token='';try{sessionStorage.removeItem(key)}catch{}}
        render(data);
      }
    });
    current.on('close',()=>{if(channel===current)retryJoin()});
    current.on('error',()=>{if(channel===current)retryJoin()});
  }
  peer=new Peer({secure:true});
  peer.on('open',()=>{if(!connected)link()});
  peer.on('error',err=>{
    if(peer.destroyed)el('connection').textContent='Room service unavailable. Go back and try again.';
    else if(!connected)retryJoin();
  });
}
window.boot=()=>{
  el('problem').textContent='';
  el('hostNow').disabled=el('joinNow').disabled=false;
  el('hostNow').onclick=()=>{
    hosting=true;
    enter();
    draw();
    el('room').hidden=false;
    button(el('room'),'Connect phones',invite,'mint');
  };
  el('joinNow').onclick=()=>join(el('code').value.trim().toUpperCase());
  const code=location.hash.slice(1);
  if(code)join(code);
  el('leave').onclick=()=>{
    if(hosting && read('host').stage!=='lobby'){
      if(!confirm('End this match and clear the scores?'))return;
      move('lobby');
      return;
    }
    location.replace(new URL('./',location.href));
  };
};
