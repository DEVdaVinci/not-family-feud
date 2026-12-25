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
function installState(){
  const installed=window.matchMedia('(display-mode: standalone)').matches || navigator.standalone;
  const embedded=/; wv\)/.test(navigator.userAgent);
  el('installHelp').hidden=installed||embedded;
  el('install').hidden=installed||embedded||!installPrompt;
  if(installed||embedded)el('installStatus').textContent='Running in the app';
  else if(/Android/.test(navigator.userAgent)){
    el('installStatus').textContent='For an app icon in your app drawer, choose Install in Chrome. If you only see Create shortcut, open this link in Chrome directly.';
  }
}
installState();
window.addEventListener('appinstalled',()=>{
  el('installHelp').hidden=true;
  el('install').hidden=true;
  el('installStatus').textContent='Installation started. Look for Poll Party in your apps.';
});
window.addEventListener('beforeinstallprompt',event=>{
  event.preventDefault();
  installPrompt=event;
  installState();
});
el('install').onclick=async()=>{
  if(installPrompt)await installPrompt.prompt();
  el('install').hidden=true;
  installPrompt=null;
};

async function stayAwake(){
  if(!hosting || document.hidden || !navigator.wakeLock)return;
  try{await navigator.wakeLock.request('screen')}catch{}
}
document.addEventListener('visibilitychange',stayAwake);
function enter(){
  stayAwake();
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
  window.isScorekeeper=true;
  render(s);
  drawHost(s);
}
function update(){
  draw();
  for(const [conn,id] of connections){
    if(conn.open)conn.send(JSON.stringify(playerView(id,conn)));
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
  conn.on('open',()=>conn.send(JSON.stringify(playerView('',conn))));
  conn.on('data',raw=>{
    if(!connections.has(conn)||typeof raw!=='string'||raw.length>18000)return;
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
      if(!resume)portraits.set(id,validFace(m.face)?m.face:connections.size%8);
      conn.portraitList=null;
      connections.set(conn,id);
      conn.send(JSON.stringify({token:id}));
    }else if(!window.command(JSON.stringify({op:'submit',id,value:m.value,rev:m.rev}))){
      if(m.value==='buzz'||m.value==='practice')return;
      warn('Turn changed. Check the board.');
      return;
    }else if(m.value===true && validFace(m.face) && portraits.get(id)!==m.face){
      portraits.set(id,m.face);
      for(const client of connections.keys())client.portraitList=null;
    }
    update();
  });
}
function callJoin(id,name,team){
  return window.command(JSON.stringify({op:'join',id,name,team}));
}
function relay(){
  const urls=el('turnUrl').value.trim();
  const username=el('turnUser').value.trim();
  const credential=el('turnPassword').value;
  if(!urls&&!username&&!credential)return null;
  if(!/^turns?:[^\s@/]+$/i.test(urls)||!username||!credential){
    throw Error('Enter a TURN address, username and temporary password, or clear all three.');
  }
  return {urls,username,credential};
}

// Test allocation before sharing a room. Nothing is written to the room URL.
el('testTurn').onclick=async()=>{
  const label=el('turnResult');
  let probe;
  try{
    const server=relay();
    if(!server){label.textContent='Enter the relay details first.';return}
    probe=new RTCPeerConnection({iceServers:[server],iceTransportPolicy:'relay'});
    el('testTurn').disabled=true;
    label.textContent='Checking relay…';
    const available=new Promise(resolve=>{
      const timer=setTimeout(()=>resolve(false),12000);
      probe.onicecandidate=event=>{
        if(!event.candidate || event.candidate.type==='relay'){
          clearTimeout(timer);
          resolve(!!event.candidate);
        }
      };
    });
    probe.createDataChannel('check');
    await probe.setLocalDescription(await probe.createOffer());
    label.textContent=await available?'Relay available. Open your room.':'Relay unavailable. Check the address, credentials and network.';
  }catch{
    label.textContent='Check the TURN address and temporary credentials.';
  }finally{
    probe?.close();
    el('testTurn').disabled=false;
  }
};
function connectionOptions(server=null){
  const iceServers=[{urls:'stun:stun.l.google.com:19302'}];
  if(server)iceServers.push(server);
  return {secure:true,config:{iceServers,sdpSemantics:'unified-plan'}};
}
function invite(){
  const panel=el('room');
  let server;
  try{server=relay()}catch(error){
    el('relaySettings').open=true;
    el('turnResult').textContent=error.message;
    return;
  }
  el('relaySettings').hidden=true;
  panel.replaceChildren();
  put(panel,'p','Connecting to the room service…');
  roomCode=makeCode();
  draw();
  peer=new Peer(prefix+roomCode,connectionOptions(server));
  peer.on('connection',accept);
  peer.on('open',()=>{
    panel.replaceChildren();
    put(panel,'small',server?'Join with this code • Relay configured':'Join with this code');
    put(panel,'p','');
    put(panel,'strong',roomCode);
    put(panel,'p','Share the code or room link. Each player picks a team and taps Ready up.');
    const card=put(panel,'details','');
    put(card,'summary','Show QR code');
    const url=new URL('./',location.href);
    url.hash=roomCode;
    const qr=put(card,'canvas','');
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
    el('relaySettings').hidden=false;
    button(panel,'Retry',()=>{peer.destroy();invite()});
  });
}
function join(code){
  code=code.replace(/[\s-]/g,'').toUpperCase();
  if(!/^[A-HJ-NP-Z2-9]{8}$/.test(code)){
    el('problem').textContent='Enter the eight characters on the host screen.';
    return;
  }
  let relayServer;
  try{relayServer=relay()}catch(error){
    el('relaySettings').open=true;
    el('turnResult').textContent=error.message;
    return;
  }
  history.replaceState(null,'','#'+code);
  // A typed code changes the room after the shared controller script runs.
  key='party'+location.hash;
  try{token=sessionStorage.getItem(key)||''}catch{token=''}
  enter();
  let channel;
  let misses=0;
  el('connection').textContent='Connecting to the host…';
  function retryJoin(){
    if(retry)return;
    connected=false;
    el('controls').inert=true;
    misses++;
    el('connection').textContent=misses<3
      ? 'Trying again… Check the room code and keep the host online.'
      : 'Still trying. Ask the host to keep the game open. Try another internet connection. If direct play is blocked, the host can open a new room with a relay.';
    retry=setTimeout(()=>{retry=null;link()},2500);
  }
  function link(){
    if(peer.destroyed)return;
    if(peer.disconnected){peer.reconnect();return}
    channel=peer.connect(prefix+code,{reliable:true,serialization:'json'});
    const current=channel;
    const timer=setTimeout(()=>{if(!current.open)current.close();if(!current.open&&channel===current)retryJoin()},12000);
    current.on('open',()=>{
      clearTimeout(timer);
      if(current!==channel){current.close();return}
      clearTimeout(retry);retry=null;
      connected=true;
      misses=0;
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
        if(data.faces)remoteFaces=data.faces;
        render(data);
      }
    });
    current.on('close',()=>{if(channel===current)retryJoin()});
    current.on('error',()=>{if(channel===current)retryJoin()});
  }
  peer=new Peer(connectionOptions(relayServer));
  peer.on('open',()=>{if(!connected)link()});
  peer.on('error',err=>{
    if(peer.destroyed)el('connection').textContent='Room service unavailable. Go back and try again.';
    else if(!connected)retryJoin();
  });
}
window.boot=()=>{
  setupMenu();
  if(/; wv\)/.test(navigator.userAgent)){
    const local=put(el('home'),'a','Offline & local Wi-Fi host');
    local.href='./?wifi';
    local.className='nativeLink';
  }
  el('problem').textContent='';
  el('hostNow').disabled=el('joinNow').disabled=false;
  el('hostNow').onclick=()=>{
    hosting=true;
    enter();
    draw();
    el('room').hidden=false;
    el('studio').after(el('room'));
    el('room').after(el('relaySettings'));
    el('relaySettings').hidden=false;
    button(el('room'),'Connect phones',invite,'mint');
  };
  el('joinNow').onclick=()=>join(el('code').value.trim().toUpperCase());
  const code=location.hash.slice(1);
  el('code').onkeydown=e=>{if(e.key==='Enter')el('joinNow').click()};
  if(code)join(code);
  el('leave').onclick=()=>{
    if(hosting && read('host').stage!=='lobby'){
      if(!confirm('End this match and clear the scores?'))return;
      if(!solo){move('lobby');return}
    }
    location.replace(new URL('./',location.href));
  };
};
