const fs = require('node:fs');
const {execFileSync} = require('node:child_process');
const {createHash} = require('node:crypto');
const {PNG} = require('pngjs');
const out='build/site/';
fs.mkdirSync(out,{recursive:true});
const dart=process.platform==='win32'
  ? require('node:path').join(require('node:path').dirname(execFileSync('where.exe',['flutter.bat'],{encoding:'utf8'}).split(/\r?\n/)[0]),'cache','dart-sdk','bin','dart.exe')
  : 'dart';
execFileSync(dart,['compile','js','-O2','--no-source-maps','site/engine.dart','-o',out+'game.js'],{stdio:'inherit'});
fs.rmSync(out+'game.js.deps',{force:true});
const remote=fs.readFileSync('assets/remote.html','utf8');
const style=remote.split('<style>')[1].split('</style>')[0];
const body=remote.split('</style>')[1].split('<script>')[0];
const controls=remote.split('<script>')[1].split('function connect(){')[0]
  .replace('location.pathname','location.hash');
if(!controls.includes('function render(')||controls.includes('new WebSocket'))throw Error('Check the player template');
const app=fs.readFileSync('site/app.js','utf8');
const data=['deck.json','prompts.txt'].map(name=>JSON.stringify(fs.readFileSync('assets/'+name,'utf8')));
require('esbuild').buildSync({
  stdin:{contents:'window.deckText='+data[0]+';window.promptText='+data[1]+';\n'+controls+'\n'+app, resolveDir:process.cwd()},
  bundle:true,platform:'browser',outfile:out+'app.js',minify:true,legalComments:'eof'
});
fs.copyFileSync('site/manifest.webmanifest',out+'manifest.webmanifest');
for(const width of [180,192,512]){
  const png=new PNG({width,height:width});
  for(let y=0;y<width;y++) for(let x=0;x<width;x++){
    const u=x/width,v=y/width;
    let color=[22,20,55];
    for(const [cx,cy,r,rgb] of [[.36,.55,.19,[255,145,127]],[.65,.37,.15,[107,223,207]],[.685,.7,.085,[255,218,108]]]){
      if((u-cx)**2+(v-cy)**2<r*r)color=rgb;
    }
    png.data.set([...color,255],4*(y*width+x));
  }
  fs.writeFileSync(out+'icon-'+width+'.png',PNG.sync.write(png));
}
const index=fs.readFileSync('site/index.html','utf8').replace('/*CONTROLLER*/',style).replace('<!--PLAYER-->',body);
const worker=fs.readFileSync('site/sw.js','utf8');
const hash=createHash('sha256').update(index).update(worker);
for(const file of fs.readdirSync(out).sort()){
  if(/^(app.js|game.js|manifest.webmanifest|icon-\d+.png)$/.test(file))hash.update(fs.readFileSync(out+file));
}
const version=hash.digest('hex').slice(0,12);
for(const [name,template] of [['index.html',index],['sw.js',worker]])fs.writeFileSync(out+name,template.replaceAll('__VERSION__',version));
console.log('Poll Party',version);
