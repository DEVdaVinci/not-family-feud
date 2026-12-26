// The host alone receives the answer key. The studio uses the same public
// ranks and turn information on the host, phones and audience displays.
const portraits=new Map();
let remoteFaces=[], profileName='', portrait=0, solo=false, feedbackKey='', audioCtx;
let soloRound=-1, found=[], misses=0, personal=0, soloNote='', soloDone=false;
const opts={sound:true,large:false,still:false};
const loadPref=(k,fallback)=>{try{return JSON.parse(localStorage.getItem('pp.'+k))??fallback}catch{return fallback}};
const savePref=(k,v)=>{try{localStorage.setItem('pp.'+k,JSON.stringify(v));return true}catch{return false}};
const validFace=v=>Number.isInteger(v)&&v>=0&&v<8||
  typeof v==='string'&&v.length<15500&&/^data:image\/jpeg;base64,[A-Za-z0-9+/]+=*$/.test(v);
window.lobbyFace=(row,index)=>face(row,index);
function face(parent,n){
  const node=put(parent,'span','','avatar');
  if(typeof n==='string'&&validFace(n)){
    const img=put(node,'img','');img.alt='';img.src=n;
  }else{
    const idx=Number.isInteger(n)?n%8:0;
    node.style.backgroundPosition=(idx%4)*100/3+'% '+(idx<4?'0%':'100%');
  }
  return node;
}
function showProfile(){
  const panel=el('portrait');panel.replaceChildren();face(panel,portrait);
  el('profile').lastChild.textContent=profileName||'My profile';
}
function popup(title){
  const box=el('inside');
  box.replaceChildren();
  put(box,'h2',title);
  el('pop').showModal();
  return box;
}
function shareRoom(room){
  const panel=put(popup('Invite players'),'div','','roomInvite');
  put(panel,'small','Room code');
  put(panel,'strong',room.code);
  const qr=put(panel,'canvas','');
  qr.setAttribute('role','img');
  qr.setAttribute('aria-label','Scan to join room '+room.code);
  QRCode.toCanvas(qr,room.url,{width:220}).catch(()=>{qr.hidden=true});
  put(panel,'p','Scan the code or send the link. Returning players should open it in the same browser.');
  if(navigator.share){
    button(panel,'Share room',async()=>{
      try{await navigator.share({title:'Poll Party',url:room.url})}
      catch(error){if(error.name!=='AbortError')status.textContent='Use Copy room link instead.'}
    },'mint');
  }
  button(panel,'Copy room link',async()=>{
    try{
      await navigator.clipboard.writeText(room.url);
      status.textContent='Link copied';
    }catch{
      field.focus();
      field.select();
      status.textContent='Press and hold the link to copy it.';
    }
  });
  const status=put(panel,'small','');
  status.setAttribute('role','status');
  const field=put(panel,'input','');
  field.setAttribute('aria-label','Room link');
  field.value=room.url;
  field.readOnly=true;
  field.onclick=()=>field.select();
}
function roomButton(parent,room){
  const open=button(parent,'Invite',()=>shareRoom(room),'alt');
  open.id='invitePlayers';
  open.setAttribute('aria-haspopup','dialog');
  put(open,'b',room.code).id='inviteCode';
}
function avatars(parent,choose){
  const grid=put(parent,'div','','portraits');
  const labels=['Yellow hoodie','Teal polo','Pink shirt','Green sweatshirt','Orange blouse','Red sweater','Purple overalls','Blue shirt'];
  for(let n=0;n<8;n++){
    const pick=button(grid,'',()=>choose(n),'pic');
    pick.setAttribute('aria-label',labels[n]);face(pick,n);
  }
}
function editProfile(){
  const box=popup('My profile');
  const preview=put(box,'div','','preview');
  let next=portrait;
  function show(n){next=n;preview.replaceChildren();face(preview,n)}
  show(next);
  const name=put(box,'label','Your nickname');
  const input=put(name,'input','');
  input.value=profileName;
  input.maxLength=18;
  avatars(box,show);
  const upload=put(box,'label','Choose a photo','upload');
  const field=put(upload,'input','');
  field.type='file';field.accept='image/*';
  const help=put(box,'small','Your picture stays on this phone until you join a room. Players in that room can see your portrait.');
  const save=button(box,'Save profile',()=>{
    profileName=input.value.trim();portrait=next;
    const stored=savePref('player',[profileName,portrait]);
    showProfile();
    el('pop').close();
    if(!stored)el('problem').textContent='Profile available for this session only.';
  });
  field.onchange=async()=>{
    const file=field.files[0];
    if(!file)return;
    save.disabled=true;
    try{
      const img=await createImageBitmap(file);
      const canvas=document.createElement('canvas');
      canvas.width=canvas.height=96;
      const ctx=canvas.getContext('2d');
      let y=.5,zoom=1;
      const crop=()=>{
        const size=Math.min(img.width,img.height)/zoom;
        ctx.fillStyle='#464181';ctx.fillRect(0,0,96,96);
        ctx.drawImage(img,(img.width-size)/2,(img.height-size)*y,size,size,0,0,96,96);
        const photo=canvas.toDataURL('image/jpeg',.76);
        if(!validFace(photo))throw Error();
        show(photo);
      };
      help.replaceChildren();
      const slide=(label,min,max,initial,fn)=>{
        const slider=put(put(help,'label',label),'input','');
        slider.type='range';slider.min=min;slider.max=max;slider.value=initial;
        slider.oninput=()=>{fn(+slider.value);crop()};
      };
      slide('Zoom',100,320,100,x=>zoom=x/100);
      slide('Move up or down',0,100,50,x=>y=x/100);
      crop();
    }catch{help.textContent='Choose a smaller JPEG or PNG, or pick a character.'}
    finally{save.disabled=false}
  };
}
function applySettings(){
  document.body.classList.toggle('large',opts.large);
  document.body.classList.toggle('still',opts.still);
}
function setupMenu(){
  Object.assign(opts,loadPref('options',{}));
  const saved=loadPref('player',['',0]);
  profileName=saved[0]||'';
  portrait=validFace(saved[1])?saved[1]:0;
  showProfile();applySettings();
  el('profile').onclick=editProfile;
  el('settings').onclick=()=>{
    const box=popup('Settings');
    for(const [k,title] of Object.entries({sound:'Sound effects',large:'Larger text',still:'Reduce motion'})){
      const line=put(box,'label',title,'setting');
      const check=put(line,'input','');
      check.type='checkbox';check.checked=opts[k];
      check.onchange=()=>{opts[k]=check.checked;savePref('options',opts);applySettings()};
    }
    button(box,'How to play',()=>{el('pop').close();el('rules').open=true;el('rules').scrollIntoView()});
    button(box,'Done',()=>el('pop').close(),'alt');
  };
  for(const id of ['launchSolo','openJoin'])el(id).disabled=false;
  el('openJoin').onclick=()=>{
    el('menu').hidden=true;
    el('joinPanel').hidden=false;
    el('code').focus();
  };
  el('backHome').onclick=()=>{
    el('menu').hidden=false;
    el('joinPanel').hidden=true;
    el('problem').textContent='';
  };
  el('launchSolo').onclick=()=>{
    hosting=solo=true;
    enter();
    move('startSolo',3);
  };
  document.addEventListener('click',()=>{
    if(opts.sound && window.AudioContext){
      try{audioCtx??=new AudioContext();if(audioCtx.state==='suspended')audioCtx.resume().catch(()=>{})}catch{}
    }
  },{capture:true});
}
window.getPortrait=()=>portrait;
window.pickPlayer=field=>{
  if(field)field.value=profileName;
  else if(state?.name){
    const index=state.cast.findIndex(p=>p[0]===state.name);
    if(validFace(remoteFaces[index]))portrait=remoteFaces[index];
  }
  const panel=put(el('controls'),'div','','chooser');
  const pick=put(panel,'div','','preview');
  const choose=n=>{
    portrait=n;
    pick.replaceChildren();
    face(pick,n);
    for(const [i,b] of panel.querySelectorAll('.pic').entries()){
      b.setAttribute('aria-pressed',String(i===n));
    }
  };
  avatars(panel,choose);
  choose(portrait);
};
function playerView(id,conn){
  const s=withGuests(read('view',id),conn);
  const ids=read('host').players.map(p=>p[0]);
  const stamp=ids.join(',');
  if(conn.portraitList!==stamp){
    s.faces=ids.map((id,i)=>portraits.get(id)??i%8);
    conn.portraitList=stamp;
  }
  return s;
}
function notify(hit){
  const signal=el('signal');
  signal.className=hit?'correct':'incorrect';
  signal.textContent=hit?'✓':'×';
  signal.setAttribute('aria-label',hit?'Correct answer':'Miss');
  signal.getAnimations().forEach(a=>a.cancel());
  if(opts.still||matchMedia('(prefers-reduced-motion: reduce)').matches){
    clearTimeout(signal.timer);
    signal.style.opacity='1';
    signal.timer=setTimeout(()=>signal.style.opacity='0',950);
  }else signal.animate([{opacity:0,transform:'scale(.35)'},{opacity:1,offset:.18,transform:'scale(1.08)'},{opacity:1,offset:.65,transform:'scale(1)'},{opacity:0,transform:'scale(.88)'}],{duration:900});
  if(!audioCtx||!opts.sound)return;
  const tone=audioCtx.createOscillator(),gain=audioCtx.createGain(),t=audioCtx.currentTime;
  tone.type=hit?'sine':'sawtooth';tone.frequency.value=hit?920:95;
  gain.gain.setValueAtTime(.06,t);gain.gain.exponentialRampToValueAtTime(.0001,t+.32);
  tone.connect(gain);gain.connect(audioCtx.destination);tone.start();tone.stop(t+.34);
}

function podium(parent,s,side){
  const group=put(parent,'section','',side?'stand aqua':'stand red');
  const members=(s.cast||[]).map((p,i)=>[p,i]).filter(([p])=>p[1]===side);
  const line=put(group,'div','','people');
  if(!members.length && s.stage!=='lobby'){
    for(const n of side?[2,3]:[0,1])face(line,n);
  }
  for(const [[name,,online,,ready],i] of members){
    const item=put(line,'div','',online?'person':'person away');
    if(s.turn===name)item.classList.add('active');
    face(item,hosting?portraits.get(s.players[i][0])??i%8:remoteFaces[i]??i%8);
    put(item,'span',name);
    if(s.stage==='lobby')put(item,'small',!online?'Offline':ready?'✓ Ready':'Waiting',ready?'checked':'pending');
    item.title=name+(online?'':' offline');
  }
  const desk=put(group,'div','','desk');
  put(desk,'strong',s.teams[side]);
  put(desk,'b',s.stage==='lobby'?members.filter(([p])=>p[4]).length+' / '+members.length+' ready':s.scores[side]);
}
let previousRound,visibleTiles=[],lastEvent=0;
window.showStage=s=>{
  const studio=el('studio');
  const invite=window.roomInvite();
  if(s.buzz && !el('controls').querySelector('.buzz'))window.scrollTo(0,0);
  studio.replaceChildren();
  el('slots').hidden=true;
  el('game').dataset.phase=s.buzz?'buzz':s.stage;
  el('game').classList.toggle('judge',hosting&&!s.name);
  const lobby=s.stage==='lobby',finish=s.stage==='finish';
  if(lobby&&!solo&&(roomCode||s.name||!hosting)){
    if(invite)roomButton(studio,invite);
    if(s.name)put(studio,'div',(hosting?'Host and play • ':'')+s.name+' · '+s.teams[s.team],'mySeat');
    else if(hosting)put(studio,'div','Host only • You judge both teams','mySeat');
    if(hosting && failedAttempt)put(studio,'small',failedAttempt,'joinFailure');
    previousRound=null;
    return;
  }
  const head=put(studio,'div','','showhead');
  if(invite)roomButton(head,invite);
  else put(head,'strong','Poll Party');
  put(head,'span',lobby?'Game lobby':finish?'Final scores':s.round?'Round '+s.round+' / '+s.total:'Family poll');
  const stage=put(studio,'div','','arena');
  if(solo){
    const side=put(stage,'div','','stand red');
    face(side,portrait);
    const desk=put(side,'div','','desk');
    put(desk,'strong',profileName||'You');put(desk,'b',personal);
  }else podium(stage,s,0);
  const center=put(stage,'div','','center');
  const host=put(center,'img','');
  host.src='presenter.webp';host.alt='Game host';
  if(solo){
    const right=put(stage,'div','','stand aqua');
    const d=put(right,'div','','desk');
    put(d,'strong','Best');put(d,'b',Math.max(personal,Number(loadPref('best',0))));
  }else podium(stage,s,1);
  const screen=put(stage,'section','','board');
  if(s.countdown){
    put(screen,'h2','Get ready');
    put(screen,'div',s.countdown,'countIn');
    put(screen,'p','Tap when the buzzer opens.');
    previousRound=null;
  }else if(lobby||s.stage==='poll'||finish){
    if(lobby){
      const ready=s.cast.filter(p=>p[4]).length;
      const both=[0,1].every(side=>s.cast.some(p=>p[1]===side));
      screen.setAttribute('role','status');
      put(screen,'h2',s.allReady?'Everyone’s ready!':s.cast.length?ready+' of '+s.cast.length+' ready':'Who’s playing?');
      let hint='Waiting for everyone to ready up';
      if(hosting&&!roomCode)hint='Create a room for phones or start to play out loud';
      else if(!hosting&&!s.name)hint='Choose a portrait and a team';
      else if(!both)hint='Each team needs a player';
      else if(s.allReady)hint=hosting?'Start when everyone is here':'Waiting for the host to start';
      if(s.practiceOpen)hint='Practice • Buzz in now!';
      if(s.practiceWinner)hint=s.practiceWinner+' won the practice buzz!';
      put(screen,'p',hint);
    }else{
      put(screen,'h2',s.stage==='poll'?'Family poll':solo?'You scored '+personal+' points!':s.status);
      put(screen,'p',s.stage==='poll'?'Send your own answers in private':'Thanks for playing!');
    }
    previousRound=null;
  }else{
    if(solo && s.round!==soloRound){
      soloRound=s.round;found=[];misses=0;soloNote='';soloDone=false;
    }
    const changed=previousRound!==s.round;
    if(changed){visibleTiles=[];previousRound=s.round}
    put(screen,'h2',s.question).id='boardQuestion';
    const points=put(screen,'div','','meter');
    put(points,'span','×'+s.bonus+' points');
    put(points,'strong',(solo?'':'Bank · ')+(solo?found.reduce((sum,i)=>sum+s.answers[i][1]*s.bonus,0):s.bank)+' pts');
    const strikes=put(points,'span','','marks');
    for(let i=0;i<3;i++)put(strikes,'b','×',i<(solo?misses:s.strikes)?'on':'');
    const list=put(screen,'div','','tiles');
    const slots=solo?s.answers.map((a,i)=>found.includes(i)||soloDone?a:null):s.slots;
    slots.forEach((slot,i)=>{
      const tile=put(list,'div','','tile');
      if(slot){
        tile.classList.add('known');
        if(!visibleTiles[i]){
          tile.classList.add('flip');
          tile.style.animationDelay=(s.stage==='reveal'||soloDone?i*90:0)+'ms';
        }
        put(tile,'span',slot[0]);put(tile,'b',slot[1]);
        if(solo?!found.includes(i):!slot[2])tile.classList.add('missed');
      }else put(tile,'b',i+1);
    });
    visibleTiles=slots.map(Boolean);
    if(!solo && s.judged!==lastEvent && s.result!=null && !changed)notify(s.result>=0);
  }
  lastEvent=s.judged;
  if(!solo && s.result===-1 && !lobby && !finish)put(studio,'p','× Miss · 0 points','lastMiss');
  if(!lobby&&!finish)put(studio,'p',solo?soloNote||'Guess a top answer. Three misses end the round.':s.status,'turn');

  if(s.credit&&!hosting)put(studio,'small',s.credit);
};
function playSolo(s,box){
  if(s.stage==='finish'){
    put(box,'p','Your best score: '+loadPref('best',0));
    button(box,'Play again',()=>{personal=0;soloRound=-1;move('startSolo',3)});
    return;
  }
  if(soloDone){
    button(box,s.round===s.total?'See my score':'Next round',()=>move('advanceSolo'));
    const source=put(box,'a',s.credit+' · '+s.answers.map(a=>a[2]).join(' / '));
    if(/^https:\/\//.test(s.source)){source.href=s.source;source.target='_blank';source.rel='noreferrer'}
    return;
  }
  const field=put(box,'input','');
  field.setAttribute('aria-label','Your answer');
  field.placeholder='Type your answer';
  field.maxLength=60;
  function guess(skip=false){
    const value=field.value.trim();
    if(!value&&!skip){field.focus();return}
    const index=skip?-1:call('match',value);
    if(found.includes(index)){field.value='';el('studio').querySelector('.turn').textContent='Already revealed. Try another answer.';return}
    if(index>=0){
      found.push(index);personal+=s.answers[index][1]*s.bonus;
      soloNote='Correct! '+s.answers[index][0]+' • +'+s.answers[index][1]*s.bonus;
    }else{
      misses++;
      soloNote='Miss! '+(3-misses)+' chances left.';
    }
    soloDone=misses>=3||found.length===s.answers.length;
    if(soloDone){
      savePref('best',Math.max(personal,loadPref('best',0)));
      soloNote=found.length===s.answers.length?'Perfect board!':'Round complete';
    }
    draw();notify(index>=0);
    if(!soloDone)el('controls').querySelector('input').focus();
  }
  field.onkeydown=e=>{if(e.key==='Enter')guess()};
  button(box,'Submit answer',()=>guess());
  button(box,'Show a hint',()=>{
    const remaining=s.answers.findIndex((answer,i)=>!found.includes(i));
    const clue=s.answers[remaining][0].split(' ').map(word=>word.slice(0,1)+'•'.repeat(Math.max(0,word.length-1))).join(' ');
    el('studio').querySelector('.turn').textContent='Answer '+(remaining+1)+' starts like this: '+clue;
  },'alt');
  button(box,'Skip a guess',()=>guess(true),'alt');
}
function drawHost(s){
  const box=el('host');
  box.replaceChildren();
  if(!s.name)el('controls').replaceChildren();
  if(s.mine||(!s.turn&&s.name))secret=false;
  el('room').hidden=s.stage!=='lobby'||solo;
  el('relaySettings').hidden=s.stage!=='lobby'||!!roomCode||solo;
  if(solo){playSolo(s,el('controls'));return}
  const action=(title,op,value,css)=>button(box,title,()=>move(op,value,s.rev),css);
  if(s.stage==='lobby'){
    button(box,'Name teams',()=>{
      const panel=popup('Team names');
      const fields=s.teams.map((name,i)=>{
        const field=put(put(panel,'label',i?'Blue team':'Red team'),'input','');
        field.value=name;
        field.maxLength=18;
        return field;
      });
      const error=put(panel,'p','');
      error.setAttribute('role','alert');
      button(panel,'Save names',()=>{
        if(!call('teams',fields.map(f=>f.value))){
          error.textContent='Enter two different team names.';
          return;
        }
        el('pop').close();
        update();
      },'mint');
    },'alt');
    put(box,'h2','Game length');
    const select=put(box,'select','');
    select.setAttribute('aria-label','Rounds');
    for(const n of [3,5,7]){
      const opt=put(select,'option',n+' rounds');
      opt.value=n;
      opt.selected=n===count;
    }
    select.onchange=()=>count=Number(select.value);
    if(s.players.length>1&&!s.balanced)put(box,'p','Shuffle teams or ask someone to switch sides.');
    if(s.name&&s.players.length===1&&roomCode)put(box,'p','Invite someone to join the opposite team.');
    const start=button(box,'Start game',()=>move('start',count));
    start.disabled=!!(roomCode||s.players.length)&&!s.allReady;
    if(s.players.length)button(box,'Poll the family',()=>move('poll',count),'mint').disabled=!s.allReady;
    if(s.players.some(p=>p[3])){
      const label=s.practiceOpen?'Stop practice':s.practiceWinner?'Practice again':'Practice buzz';
      action(label,'practice',!s.practiceOpen,'alt');
    }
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
  if(s.countdown)return;
  if(s.stage==='buzz'){
    if(s.name)return;
    if(s.cast.some(p=>p[2])){
      put(box,'p','Buzzers are live on every player’s phone.');
    }else{
      s.teams.forEach((t,i)=>action(t,'buzz',i,i?'mint':'coral'));
    }
  }else if(s.stage==='choice'){
    if(s.name&&s.cast.some(p=>p[0]===s.turn&&p[2]))return;
    action('Play','choose',false);
    action('Pass','choose',true);
  }else if(s.stage==='reveal'){
    action(s.round===s.total?'Final scores':'Next round','next');
    const link=put(box,'a',s.credit+' · Survey source');
    if(/^https:\/\//.test(s.source)){link.href=s.source;link.target='_blank';link.rel='noreferrer'}
  }else{
    if(s.name&&!s.guess&&s.cast.some(p=>p[0]===s.turn&&p[2]))return;
    put(box,'p',s.guess||'Wait for a phone or listen for a spoken guess.');
    if(s.suggested!=null){
      const [label,points]=s.answers[s.suggested];
      action('Accept '+label+' · '+points+' pts','judge',s.suggested,'mint');
      put(box,'small','Suggested match. Choose Accept or Miss to score this guess.');
    }else if(s.guess&&!s.mine){
      const idx=call('match',s.guess);
      put(box,'small',idx>=0?'Already revealed. Check for a repeat.':'Check the wording before marking a miss.');
    }
    if(s.mine){
      if(s.suggested==null)put(box,'small','No new match for your guess.');
      action('× Miss · 0 pts','judge',null,'coral');
      return;
    }
    if(!secret&&s.suggested==null)put(box,'small','Keep your screen private while judging.');
    button(box,secret?'Hide answers':'Judge guess',()=>{secret=!secret;draw()});
    action(s.stage==='steal'?'Steal missed':'× Miss · 0 pts','judge',null,'coral');
    if(secret)s.answers.forEach(([label,points],i)=>{
      if(!s.slots[i]?.[2])action((i+1)+'   '+label+' · '+points+' pts','judge',i,'mint');
    });
  }
}
