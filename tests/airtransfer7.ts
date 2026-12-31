import {compareVideoAudits} from '../script/check-video-sync.ts';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const read = (path: string) => readFileSync(path,'utf8');
const app = JSON.parse(read('app.manifest.json'));
const native = (name: string) => read('src/native/' + name);
const info = native('Resources/Info.plist');
const launch = native(app.daemonLabel + '.plist');
const daemon = native('daemon/main.m');
const tweak = native('tweak/Tweak.m');
const pack = read('script/package-ios.sh');
for (const value of [app.name, app.displayName, app.version, app.bundleId, app.minIosVersion]) {
  assert(info.includes('<string>' + value + '</string>'), value);
}
for (const value of [app.daemonLabel, '/usr/local/bin/' + app.daemonName]) assert(launch.includes(value));
for (const value of [app.name+'.ipa', app.tweakName+'.dylib', app.daemonLabel+'.plist',
  app.runtimeDir+'/'+app.jsBundleName, app.description, app.bundleId+'_'+app.version]) assert(pack.includes(value), value);
for (const source of [daemon,tweak,native('main.m')]) {
  assert(source.includes(app.notifyPrefix + '.toggle'));
  assert(source.includes(app.runtimeDir));
}
assert(native('daemon/Makefile').includes('iphone:clang:'+app.sdkVersion+':'+app.minIosVersion));
assert(native('tweak/Makefile').includes('ARCHS := '+app.archs));
assert(read('src/host/ios7.ts').includes("options.title || '"+app.defaultTitle+"'"));
assert(!pack.includes('kTCCServiceMicrophone'));
assert(daemon.includes('PostStateSync(((uint64_t)getpid() << 16) | (uint16_t)self.boundPort)'));
assert(tweak.includes('kill(pid, 0)') && tweak.includes('gBadgePort > 0 ? @(gBadgePort) : nil'));
for (const marker of ['gen.appliesPreferredTrackTransform = YES', 'copyCGImageAtTime:kCMTimeZero',
  '@"genre": @""', '@"kind": movieKind', '@"artworkURL": artURL', '@"url": artURL',
  'AVMetadataiTunesMetadataKeySongName', 'AVMetadataiTunesMetadataKeyCoverArt',
  'TagQueuedMovie(avAsset, queuedPath, displayTitle, artPath)', 'AVAssetExportPresetPassthrough',
  'return VerifyMovie(', 'MPMediaItemPropertyArtwork','[before containsObject:pid]', 'AuditMovies();']) {
  assert(daemon.includes(marker), marker);
}

const payload = daemon.slice(daemon.indexOf('NSDictionary *payload =', daemon.indexOf('static NSDictionary *SaveVideoToVideosApp')), daemon.indexOf('IMP initDictImp'));
assert(payload.includes('@"itemName": displayTitle'));
assert(!/@"(is-purchased-redownload|purchaseDate|description|longDescription)"/.test(payload));
assert(payload.includes('metadata[@"itemId"] = identity[@"itemId"]'));
assert(payload.includes('avAsset.creationDate') || daemon.includes('avAsset.creationDate.dateValue'));
assert(daemon.includes('movie-identities.plist') && daemon.includes('CC_SHA256_Update'));
assert.equal(daemon.match(/respondsToSelector:@selector\(setDataType:\)/g)?.length,2);
const tagging=daemon.slice(daemon.indexOf('static BOOL TagQueuedMovie'),daemon.indexOf('static BOOL WriteVideoPoster'));
assert(!tagging.includes('DISPATCH_TIME_FOREVER'));
assert(daemon.includes('if (!poster || !TagQueuedMovie'));
assert(native('photos/AirTransferPhotos.m').includes('Poster probe parent='));
const audit=(status:string,id='18446744073709551601') =>
  'Movie audit token=sample.mp4 persistentID='+id+' file=旅行 1.mp4 original=旅行 1 current=旅行 1 status='+status+'\n';
const base=audit('unchanged');
for(const status of ['unchanged','missing-id','art-missing','title-changed','art-changed','no-baseline']){
  assert.equal(compareVideoAudits(base,base+audit(status))[0].result,status);
}
assert.equal(compareVideoAudits(base,'')[0].result,'missing-audit');
assert.equal(compareVideoAudits(base,audit('unchanged','777'))[0].result,'id-changed');
assert.equal(compareVideoAudits(audit('art-missing'),base)[0].result,'invalid-baseline');
assert.throws(()=>compareVideoAudits('',base));
console.log('Video sync audit fixtures: title, artwork, missing records, 64-bit ID and invalid baseline PASS');

// Run the shipped browser upload completion and polling functions against a simulated daemon.
const html = read('assets/index.html');
const code = html.slice(html.indexOf('  function clearImportPollTimer()'),html.indexOf('  function pumpUploadPool()'));
function exercise(result: string) {
  const notifications: string[] = [];
  const panels: string[] = [];
  const ticks: Function[] = [];
  let polls = 0;
  const context = {
    upState: {files:['demo.mp4'], batch:'xyz', uploadedVideos:['demo.mp4'], uploadedAlbums:[],
      queuedCount:1, videosCount:1, importPollSeq:0},
    meta:{host:'ios7'}, clearUploadStallTimer(){},clearTimeout(){},el(){return {};},
    fetchFileList(){},fetchSyncedAlbums(){},
    updateUploadPanel(text:string){panels.push(text);},
    notifyIos7UploadComplete(title:string){notifications.push(title);},
    setTimeout(fn:Function){ticks.push(fn);return ticks.length;},
    XMLHttpRequest: class {
      status=200;
      responseText='';
      onload!:Function;
      open(_method:string,url:string){assert(url.includes('batch=xyz'));}
      send(){
        polls++;
        const pending = polls === 1 ? 1 : 0;
        const batchFailed = !pending && result === 'failed' ? 1 : 0;
        this.responseText=JSON.stringify({ok:true,pending,batchTotal:result==='wrong'?2:1,
          batchFailed,batchDone:1-pending-batchFailed,videos:result==='fallback'?0:1});
        this.onload();
      }
    }
  };
  vm.runInNewContext(code+'\nfinishUploadQueue();',context);
  assert.equal(notifications.length,0);
  ticks.shift()!();
  assert.equal(notifications.length,0);
  while (ticks.length && polls < 10) ticks.shift()!();
  assert.deepEqual(notifications,result==='success'?['视频']:result==='fallback'?['照片']:[]);
  if(result==='wrong') assert.match(panels.at(-1)!,/无法确认/);
  if(result==='failed') assert.match(panels.at(-1)!,/失败 1/);
}
for(const result of ['success','failed','wrong','fallback']) exercise(result);
console.log('AirTransfer7 manifest + native source checks and browser queued / verified / failed / mismatched batch / Photos fallback passed');
assert(tweak.includes('objc_getClass("SBIconView")') && tweak.includes('LayoutPort(view)') && tweak.includes('label.hidden = YES'));
