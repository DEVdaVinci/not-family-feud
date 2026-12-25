const {chromium} = require('playwright-core');
const http = require('node:http');
const fs = require('node:fs');
const assert = require('node:assert/strict');
const types={html:'text/html',js:'application/javascript',png:'image/png',webmanifest:'application/manifest+json'};
let upgrade=false;
const server=http.createServer((req,res)=>{
  const path=req.url.split('?')[0].replace(/^\/game\//,'') || 'index.html';
  if(!/^[\w.-]+$/.test(path)||!fs.existsSync('build/site/'+path)){
    res.writeHead(404).end();
    return;
  }
  res.setHeader('Content-Type',types[path.split('.').pop()]);
  const bytes=fs.readFileSync('build/site/'+path);
  if(upgrade && path==='sw.js')res.end(bytes.toString().replace("const current = prefix + '","const current = prefix + 'second-"));
  else if(upgrade && path==='index.html')res.end(bytes.toString().replace('Poll Party ·','Updated ·'));
  else res.end(bytes);
});
async function test(){
  const browser=await chromium.launch({channel:process.platform==='win32'?'chrome':undefined,headless:true});
  try{
    const ctx=await browser.newContext({viewport:{width:370,height:805}});
    const page=await ctx.newPage();
    page.setDefaultTimeout(9000);
    const errors=[];
    page.on('pageerror',e=>{console.error(e);errors.push(e.message)});
    const url='http://127.0.0.1:'+server.address().port+'/game/';
    await page.goto(url);
    await page.evaluate(async()=>{await navigator.serviceWorker.ready});
    await page.waitForFunction(()=>navigator.serviceWorker.controller!==null);
    await ctx.setOffline(true);
    await page.reload();
    await page.click('#hostNow');
    await page.getByText('Play published polls',{exact:true}).click();
    await page.locator('#controls button').first().click();
    await page.getByText('Judge guess',{exact:true}).click();
    await page.locator('#controls button.mint').first().click();
    assert.equal(await page.locator('#question').innerText()!=='',true);
    await ctx.setOffline(false);
    upgrade=true;
    await page.evaluate(async()=>{await (await navigator.serviceWorker.ready).update()});
    await page.waitForFunction(async()=>!!(await navigator.serviceWorker.ready).waiting);
    assert.equal(await page.isVisible('#apply'),false);
    page.once('dialog',d=>d.accept());
    await page.click('#leave');
    await page.click('#leave');
    await page.click('#apply');
    await page.waitForSelector('footer:has-text("Updated")');
    await page.click('#hostNow');
    assert.deepEqual(errors,[]);
    console.log('Offline round, deferred update and new version launch passed');
    if(process.argv.includes('--room')){
      await page.click('#room button');
      const room=await page.locator('#room strong').innerText({timeout:18000});
      const player=await ctx.newPage();
      player.setDefaultTimeout(22000);
      await player.goto(url+'#'+room);
      await player.locator('#controls input').fill('Sky');
      await player.locator('#controls button').first().click();
      await page.locator('#controls button').filter({hasText:'Sky'}).waitFor();
      await page.getByText('Play published polls',{exact:true}).click();
      await player.locator('.buzz').click();
      await player.locator('#controls input').fill('Turkey');
      await player.locator('#controls button').first().click();
      await page.getByText('Turkey',{exact:true}).waitFor();
      console.log('Two browser room test passed');
    }
  }finally{await browser.close()}
}
server.listen(0,'127.0.0.1',()=>test().catch(err=>{console.error(err);process.exitCode=1}).finally(()=>server.close()));
