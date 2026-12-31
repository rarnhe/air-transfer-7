import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const html = readFileSync('assets/index.html','utf8');
const setup = html.slice(html.indexOf('  function setupBadgeChoice()'), html.indexOf('  function updateHeader()'));
const choice = {value:'auto',disabled:false,onchange:null as null | (()=>void)};
const tools = {style:{display:'none'}};
const elements = {'badge-tools':tools, 'badge-choice':choice, 'badge-result':{textContent:''}};
let current = 'auto', fail = false, count = 0;
class Request {
  method = ''; value = ''; status = 200; responseText = ''; onload!:()=>void;
  open(method:string,url:string) {
    assert.equal(url,'/api/badge-mode');
    count++;
    this.method=method;
  }
  setRequestHeader(key:string,val:string) {
    assert.equal(key,'X-AirTransfer-Badge');
    this.value=val;
  }
  send() {
    assert(choice.disabled);
    if (fail) this.status=503;
    else if(this.method==='POST') current=this.value;
    else assert.equal(this.method,'GET');
    this.responseText=JSON.stringify({mode:current,ok:!fail});
    this.onload();
  }
}
function openPage(host:string,hostname:string) {
  vm.runInNewContext(setup+'\nsetupBadgeChoice();',{meta:{host},location:{hostname},
    el:(key:string)=>elements[key],XMLHttpRequest:Request});
}
openPage('ios7','192.168.1.12');
openPage('node','127.0.0.1');
assert.equal(count,0);
assert.equal(tools.style.display,'none');
openPage('ios7','127.0.0.1');
assert.equal(count,1);
assert.equal(tools.style.display,'block');
for (const mode of ['8787','ON','arrows','label','auto']) {
  assert(html.includes('option value="'+mode+'"'));
  choice.value=mode;
  choice.onchange!();
  assert.equal(current,mode);
  assert(!choice.disabled);
}
fail=true;
choice.value='ON';
choice.onchange!();
assert.equal(choice.value,'auto');
const daemon=readFileSync('src/native/daemon/main.m','utf8');
const route=daemon.slice(daemon.indexOf('@"/api/badge-mode"'),daemon.indexOf('@"/api/owner"'));
assert(route.includes('conn.remoteAddress') && route.includes('@"host"') && route.includes('@"origin"'));
assert(route.includes('mode >= ATBadgeCount') && !route.includes('cors:YES'));
const tweak=readFileSync('src/native/tweak/Tweak.m','utf8');
assert(tweak.includes('stringWithUTF8String:sample') && tweak.includes('nativeHits & bit'));
assert(tweak.includes('generation != badgeGeneration') && tweak.includes('if (bit && gBadgePort > 0)'));
console.log('Badge controls PASS: loopback, 8787, ON, ⇅, label, auto, failed update');
