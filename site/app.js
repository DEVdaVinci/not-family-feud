import { Peer } from 'peerjs';
import QRCode from 'qrcode';

const call = (op,value=null,id='',rev) => window.command(JSON.stringify({op,value,id,rev}));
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
function move(op,value,rev){
  call(op,value,'',rev);
  secret=false;
  update();
  window.scrollTo(0,0);
}
window.hostAnswer=value=>{
  const stage=state.stage;
  if(!call('hostInput',value))return;
  secret=false;
  update();
  if(stage!=='lobby')window.scrollTo(0,0);
};
let countdownTimer;
function draw(){
  const host=read('host');
  const s=roomCode||host.name?withGuests(host):host;
  if(s.countdown){
    countdownTimer??=setTimeout(()=>{
      countdownTimer=null;
      call('tick');
      update();
    },1000);
  }else{
    clearTimeout(countdownTimer);
    countdownTimer=null;
  }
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
// Only temporary seat numbers go over the wire. Connection IDs and resume
// tokens stay private to the host and the owner of the seat.
let nextGuest=0;
function withGuests(s,self){
  if(s.stage==='lobby'){
    s.guests=[];
    s.connecting=[];
    for(const [conn,id] of connections){
      if(id)continue;
      (conn.open?s.guests:s.connecting).push(conn.guestNumber);
      if(self===conn)s.guest=conn.guestNumber;
    }
  }
  return s;
}

window.hostPortrait=(s,i)=>portraits.get(s.players[i][0])??i%8;
window.removeSeat=(s,i)=>{
  const [id,name]=s.players[i];
  if(s.hostName===name||!confirm('Remove '+name+'?'))return;
  for(const [conn,key] of connections)if(key===id)conn.close();
  portraits.delete(id);
  move('remove',id);
};
window.shuffleSeats=()=>{
  const s=read('host');
  if(s.cast.some(p=>p[4])&&!confirm('Shuffle both teams? Anyone who moves will need to ready up again.'))return;
  move('shuffle');
};

function privateId(){
  return Array.from(crypto.getRandomValues(new Uint8Array(16)),
    n=>n.toString(16).padStart(2,'0')).join('');
}

let failedAttempt='';
function accept(conn){
  if(connections.size>=40){conn.close();return}
  conn.guestNumber=++nextGuest;
  connections.set(conn,'');
  failedAttempt='';
  update();
  let grace;
  let opened=false;
  const deadline=setTimeout(()=>{
    if(!conn.open){drop();conn.close()}
  },23000);
  function drop(){
    if(!connections.has(conn))return;
    clearTimeout(deadline);
    clearTimeout(grace);
    const id=connections.get(conn);
    connections.delete(conn);
    if(id){call('offline',null,id);update()}
    else{
      if(!opened)failedAttempt='A device dropped before joining. Ask them to try again with the game open.';
      update();
    }
  }
  conn.on('close',drop);
  conn.on('error',()=>{drop();conn.close()});
  conn.on('iceStateChanged',state=>{
    clearTimeout(grace);
    if(state==='disconnected')grace=setTimeout(()=>{drop();conn.close()},8000);
  });
  conn.on('open',()=>{
    clearTimeout(deadline);
    if(!connections.has(conn)){conn.close();return}
    opened=true;
    update();
  });
  conn.on('data',raw=>{
    if(!connections.has(conn)||typeof raw!=='string'||raw.length>18000)return;
    let m;
    try{m=JSON.parse(raw)}catch{return}
    if(!m||typeof m!=='object')return;
    let id=connections.get(conn);
    const warn=warning=>conn.send(JSON.stringify({...withGuests(read('view',id),conn),warning}));
    if(!id){
      // Only token IDs issued to remote devices may resume over PeerJS.
      const resume=typeof m.token==='string' && /^[a-f0-9]{32}$/.test(m.token) && !!read('view',m.token).name;
      id=resume?m.token:privateId();
      if(!resume && (typeof m.name!=='string'||![-1,0,1].includes(m.team)||
        !callJoin(id,m.name.trim(),m.team))){
        id='';
        warn(m.token?'Your previous seat is unavailable. Join again to take a new seat.':
          'Choose a unique nickname and an open team.');
        return;
      }
      if(resume){
        if(!callJoin(id,'',0)){id='';warn('Could not restore your seat. Join again.');return}
        for(const [old,key] of connections)if(key===id){
          connections.delete(old);
          if(old.open)old.send(JSON.stringify({moved:true}));
          old.close();
        }
      }
      if(!resume)portraits.set(id,validFace(m.face)?m.face:connections.size%8);
      conn.portraitList=null;
      connections.set(conn,id);
      conn.send(JSON.stringify({token:id}));
    }else if(!window.command(JSON.stringify({op:'submit',id,value:m.value,typed:m.typed,rev:m.rev}))){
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
  const iceServers=[
    {urls:'stun:stun.l.google.com:19302'},
    {urls:'stun:stun.cloudflare.com:3478'}
  ];
  if(server)iceServers.push(server);
  return {secure:true,config:{iceServers,iceCandidatePoolSize:2,sdpSemantics:'unified-plan'}};
}
// Share only the public room code, never a player's private resume token.
window.roomInvite=()=>{
  if(!roomCode)return null;
  const url=new URL(location.pathname,location.origin);
  url.hash=roomCode;
  return {code:roomCode,url:url.href};
};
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
    if(el('roomHealth')){el('roomHealth').textContent='';return}
    panel.replaceChildren();
    put(panel,'small',server?'Join with this code • Relay configured':'Join with this code');
    put(panel,'p','');
    put(panel,'strong',roomCode);
    put(panel,'p','Join a game with this code or scan the QR. Keep the host screen awake.');
    put(panel,'div','','roomHealth').id='roomHealth';
    const card=put(panel,'details','');
    put(card,'summary','Show QR code');
    const {url}=window.roomInvite();
    panel.dataset.invite=url;
    const qr=put(card,'canvas','');
    qr.id='qr';
    QRCode.toCanvas(qr,url,{width:200});
    button(panel,'Copy room link',async e=>{
      try{await navigator.clipboard.writeText(url);e.target.textContent='Link copied'}
      catch{put(panel,'p',url)}
    });
  });
  let reconnectTimer;
  function reconnectHost(){
    if(peer.destroyed||!peer.disconnected||reconnectTimer)return;
    const health=el('roomHealth');
    if(health)health.textContent='Reconnecting to the room service. New players may have to wait.';
    reconnectTimer=setTimeout(()=>{
      reconnectTimer=null;
      if(peer.disconnected&&!peer.destroyed)peer.reconnect();
    },2000);
  }
  peer.on('disconnected',reconnectHost);
  window.addEventListener('online',reconnectHost);
  peer.on('error',err=>{
    if(err.type==='peer-unavailable'||err.type==='webrtc')return;
    if(el('roomHealth')&&!peer.destroyed){
      el('roomHealth').textContent='Room service interrupted. Existing players can keep playing while the host reconnects.';
      reconnectHost();
      return;
    }
    panel.replaceChildren();
    put(panel,'p','Couldn’t open the room. Check your connection and retry.');
    el('relaySettings').hidden=false;
    button(panel,'Retry',()=>{peer.destroy();invite()});
  });
}
function join(code){
  try{code=decodeURIComponent(code)}catch{}
  code=code.split('#').pop().replace(/[\s\u200b-\u200f\u2060\ufeff-]/g,'').toUpperCase();
  if(!/^[A-HJ-NP-Z2-9]{8}$/.test(code)){
    el('problem').textContent=/^HTTP/.test(code)?'That looks like a local room. Open the full address directly in your browser on the host’s Wi-Fi.':'Enter the eight characters on the host screen.';
    el('openJoin').click();
    return;
  }
  let relayServer;
  try{relayServer=relay()}catch(error){
    el('relaySettings').open=true;
    el('turnResult').textContent=error.message;
    return;
  }
  roomCode=code;
  history.replaceState(null,'','#'+code);
  // A typed code changes the room after the shared controller script runs.
  key='party'+location.hash;
  // Keep a seat across closed tabs, even when the invitation is opened
  // from a text message. Fall back to the old session key in private mode.
  const seatKey=key+':seat';
  const tab=privateId();
  function storedSeat(){
    try{return JSON.parse(localStorage.getItem(seatKey))}catch{return null}
  }
  function saveSeat(id){
    token=id;
    try{
      if(id)localStorage.setItem(seatKey,JSON.stringify({token:id,tab}));
      else localStorage.removeItem(seatKey);
      sessionStorage.removeItem(key);
    }catch{
      try{
        if(id)sessionStorage.setItem(key,id);
        else sessionStorage.removeItem(key);
      }catch{}
    }
  }
  token=storedSeat()?.token||'';
  if(!token)try{token=sessionStorage.getItem(key)||''}catch{}
  enter();
  let channel, attempts=0, deadline, grace;
  const message=el('connection');
  message.setAttribute('role','status');
  const controls=el('controls');
  const retryButton=button(message.parentNode,'Try again now',()=>restart(),'mint');
  message.after(retryButton);
  retryButton.id='retryJoin';
  retryButton.hidden=true;
  function clearTimers(){
    clearTimeout(deadline);
    clearTimeout(grace);
    clearTimeout(retry);
    retry=null;
  }
  // The old tab must not try to take the seat back on every reconnect.
  let moved=false;
  function relinquish(){
    moved=true;
    clearTimers();
    const old=channel;
    channel=null;
    old?.close();
    peer?.destroy();
    connected=false;
    controls.inert=true;
    retryButton.hidden=true;
    message.textContent='You joined in another tab. Continue playing there.';
  }
  window.addEventListener('storage',event=>{
    if(event.key!==seatKey||!token||moved)return;
    const seat=storedSeat();
    if(seat?.token===token&&seat.tab!==tab)relinquish();
  });
  function retryJoin(reason){
    if(moved)return;
    clearTimers();
    const old=channel;
    channel=null;
    old?.close();
    connected=false;
    controls.inert=true;
    attempts++;
    message.textContent=reason;
    retryButton.hidden=false;
    if(attempts<4){
      message.textContent+=' Retrying…';
      retry=setTimeout(()=>{retry=null;link()},2000);
    }else{
      message.textContent+=' Check the code or try another network.';
    }
  }
  function restart(){
    if(connected||moved)return;
    clearTimers();
    attempts=0;
    link();
  }
  function link(){
    if(channel||connected||moved)return;
    retryButton.hidden=true;
    if(!peer||peer.destroyed){
      message.textContent='Contacting the room service…';
      const service=peer=new Peer(connectionOptions(relayServer));
      service.on('open',()=>{if(peer===service&&!connected){clearTimers();link()}});
      service.on('error',err=>{
        if(peer!==service||connected||retry)return;
        if(err.type==='peer-unavailable'&&channel){
          retryJoin('Room unavailable. Check that the host still shows this code.');
        }else if(!channel){
          retryJoin('The room service could not be reached.');
        }
      });
      deadline=setTimeout(()=>{
        if(!service.open&&!connected){
          service.destroy();
          retryJoin('The room service did not respond.');
        }
      },16000);
      return;
    }
    if(!peer.open){
      if(peer.disconnected)peer.reconnect();
      deadline=setTimeout(()=>{
        if(!peer.open&&!connected){
          peer.destroy();
          retryJoin('Could not reconnect to the room service.');
        }
      },16000);
      return;
    }
    message.textContent='Looking for the host…';
    // Use PeerJS chunking for phone portraits and large rosters.
    const current=channel=peer.connect(prefix+code,{reliable:true,serialization:'binary'});
    const fail=reason=>{if(channel===current)retryJoin(reason)};
    const blocked='Could not open a direct connection. Keep the host awake and try a different network or a room with a relay.';
    deadline=setTimeout(()=>fail(blocked),22000);
    current.on('iceStateChanged',state=>{
      if(channel!==current)return;
      clearTimeout(grace);
      if(state==='disconnected'){
        controls.inert=true;
        message.textContent='Connection interrupted. Reconnecting…';
        grace=setTimeout(()=>fail('Lost contact with the host.'),8000);
      }else if(state==='connected'||state==='completed'){
        if(connected){controls.inert=false;message.textContent=''}
      }else if(state==='checking')message.textContent='Host found. Connecting devices…';
    });
    current.on('open',()=>{
      if(current!==channel){current.close();return}
      socket={readyState:1,send:data=>current.send(data)};
      message.textContent='Connected. Loading the room…';
      if(token)send({token});
    });
    current.on('data',raw=>{
      if(channel!==current||typeof raw!=='string')return;
      const data=JSON.parse(raw);
      if(data.moved){relinquish();return}
      if(data.faces)remoteFaces=data.faces;
      // The host can broadcast an anonymous snapshot before it processes
      // our resume request. Wait for the private reply or an explicit denial.
      if(token&&!data.name&&!data.token&&!data.warning&&!data.removed)return;
      if(!connected){
        clearTimers();
        attempts=0;
        connected=true;
        controls.inert=false;
        message.textContent='';
        retryButton.hidden=true;
      }
      if(data.token){
        saveSeat(data.token);
      }else{
        if(!data.name&&token)saveSeat('');
        render(data);
      }
    });
    current.on('close',()=>fail('Lost contact with the host.'));
    current.on('error',()=>fail(current.open?'Connection interrupted.':blocked));
  }
  window.addEventListener('pagehide',()=>{
    clearTimers();
    connected=false;
    const old=channel;
    channel=null;
    old?.close();
    peer.destroy();
  });
  window.addEventListener('pageshow',event=>{if(event.persisted)restart()});
  window.addEventListener('online',restart);
  document.addEventListener('visibilitychange',()=>{if(!document.hidden&&!connected)restart()});
  link();
}
window.boot=()=>{
  setupMenu();
  if(/; wv\)/.test(navigator.userAgent)){
    const local=put(el('home'),'a','Offline & local Wi-Fi host');
    local.href='./?wifi';
    local.className='nativeLink';
  }
  el('problem').textContent='';
  el('hostNow').disabled=el('hostOnly').disabled=el('joinNow').disabled=false;
  el('hostNow').onclick=()=>openLobby(true);
  el('hostOnly').onclick=()=>openLobby(false);
  function openLobby(play){
    if(play){
      if(!call('seatHost',profileName)){
        el('problem').textContent='Choose a shorter nickname in My profile.';
        return;
      }
      portraits.set(read('host').players[0][0],portrait);
    }
    hosting=true;
    enter();
    draw();
    el('room').hidden=false;
    el('studio').after(el('room'));
    el('room').after(el('relaySettings'));
    el('relaySettings').hidden=false;
    button(el('room'),'Create room',invite,'mint');
  }
  el('joinNow').onclick=()=>join(el('code').value.trim().toUpperCase());
  const code=location.hash.slice(1);
  window.addEventListener('hashchange',()=>{
    if(location.hash.length>1&&!el('home').hidden)join(location.hash.slice(1));
  });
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
