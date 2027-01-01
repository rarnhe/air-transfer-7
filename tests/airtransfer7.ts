import {compareVideoAudits} from '../script/check-video-sync.ts';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const read = (path: string) => readFileSync(path,'utf8');
const app = JSON.parse(read('app.manifest.json'));
const native = (name: string) => read('src/native/' + name);
const info = read('Resources/Info.plist');
const launch = native(app.daemonLabel + '.plist');
const daemon = native('daemon/main.m');
const tweak = native('tweak/Tweak.m');
const pack = read('script/package-ios.sh');
assert(pack.includes('cp -R "$project/Resources" "$work/Resources"'));
const bulletin = native('bulletin/AirTransferBulletinDataProvider.m');
const bulletinMake = native('bulletin/Makefile');
const videosEntry = native('bulletin/AirTransferVideosBulletin.m');
assert(videosEntry.includes('#define AIRTRANSFER_VIDEOS 1'));
assert(videosEntry.includes('#include "AirTransferBulletinDataProvider.m"'));
for (const [name,kind,dir] of [['AirTransferBulletin','Photos','Resources'],['AirTransferVideosBulletin','Videos','VideoResources']]) {
  const plist = native('bulletin/'+dir+'/Info.plist');
  const provider = 'AirTransfer'+kind+'BulletinProvider';
  assert(plist.includes('<string>'+provider+'</string>'));
  assert(plist.includes('<string>'+name+'</string>'));
  assert(bulletin.includes('#define AirTransferAppBulletinProvider '+provider));
  assert(bulletin.includes('#define AirTransferBulletinDispatcher AirTransfer'+kind+'BulletinDispatcher'));
  assert(bulletin.includes('#define ProviderSection k'+kind+'SectionID'));
  assert(bulletinMake.includes(name+'_FILES = '));
  assert(tweak.includes('EnsureProvider(@"'+name+'.bundle")'));
  assert(pack.includes('stage_bulletin '+name+' '+dir));
  assert(pack.includes('Payload/AirTransfer7.app/daemon/'+name+'.bundle'));
  assert(pack.includes('$debroot/System/Library/BulletinBoardPlugins/'+name+'.bundle'));
}
assert.match(bulletin, /if \(!payload \|\| !\[ResolveTargetApp\(payload\) isEqualToString:ProviderTarget\]\) return;\s*if \(unlink\(path.fileSystemRepresentation\) == 0\) \[self dispatchPayload:payload\]/);
const publish = bulletin.slice(bulletin.lastIndexOf('- (void)publishRecord:'));
assert.match(publish, /saveRecordsLocked[\s\S]*buildBulletinRequestFromRecord[\s\S]*BBDataProviderAddBulletinFn\)addSym\)\(self, req\)/);
assert(!/kVideosSectionID|kPhotosSectionID|AIRTRANSFER_VIDEOS/.test(publish));
assert(!/AirTransferBannerPresenter|SBBulletinBannerController|publishBulletin:destinations:|observer:addBulletin:/.test(tweak + bulletin));
assert(bulletin.includes('return lastClearedInfo;'));
assert.equal(app.displayName, "Air Transfer");
assert.equal(info.match(/<key>CFBundleDisplayName<\/key>\s*<string>([^<]+)<\/string>/)?.[1], app.displayName);
for (const value of [app.name, app.displayName, app.version, app.bundleId, app.minIosVersion]) {
  assert(info.includes('<string>' + value + '</string>'), value);
}
for (const value of [app.daemonLabel, '/usr/local/bin/' + app.daemonName]) assert(launch.includes(value));
for (const value of [app.name+'.ipa', app.tweakName+'.dylib', app.daemonLabel+'.plist',
  app.runtimeDir+'/'+app.jsBundleName, app.description, app.bundleId+'_'+app.version]) assert(pack.includes(value), value);
for (const source of [daemon,tweak]) {
  assert(source.includes(app.notifyPrefix + '.toggle'));
  assert(source.includes(app.runtimeDir));
}
assert(native('daemon/Makefile').includes('iphone:clang:'+app.sdkVersion+':'+app.minIosVersion));
assert(native('tweak/Makefile').includes('ARCHS := '+app.archs));
assert(read('src/host/ios7.ts').includes("options.title || '"+app.defaultTitle+"'"));
assert(!pack.includes('kTCCServiceMicrophone'));
assert(daemon.includes('PostStateSync(((uint64_t)getpid() << 16) | (uint16_t)self.boundPort)'));
assert(tweak.includes('kill(pid, 0)') && tweak.includes('int port = LivePort();'));
const movie = daemon.slice(daemon.indexOf('static NSDictionary *SaveVideoToVideosApp'),daemon.indexOf('#pragma mark - Fast File Move'));
assert(movie.includes('return VerifyMovie(') && movie.includes('moveItemAtPath:filePath toPath:queuedPath'));
assert(daemon.includes('[before containsObject:pid]') && daemon.includes('AuditMovies();'));
assert(daemon.includes('movie-identities.plist') && daemon.includes('CC_SHA256_Update'));
assert(!/AVAssetExportSession|AVAssetImageGenerator|AVMutableMetadataItem|TagQueuedMovie|WriteVideoPoster|MPMediaItemPropertyArtwork/.test(daemon));
assert(movie.includes('/iTunes_Control/Music/F00') && movie.includes('newWithDictionary:properties inLibrary:db'));
const queries = daemon.slice(daemon.indexOf('static NSArray *MovieItems'),daemon.indexOf('static NSString *ReceiptPath'));
assert(queries.includes('@[@(MPMediaTypeHomeVideo), @(MPMediaTypeMovie)]'));
assert(queries.includes('[seen containsObject:pid]') && queries.includes('arrayByAddingObjectsFromArray:videos'));
assert(movie.includes('@"MediaType": @(MPMediaTypeHomeVideo)') && movie.includes('@"TotalTime"') && movie.includes('@"Title": title'));
assert(movie.includes('MovieMethod(class_getInstanceMethod') && daemon.includes('[pid isEqual:expectedPID]'));
assert(!/SaveMediaToPhotos|Purchases|sqlite3|StoreServices|AVAssetExportSession/.test(movie));
assert(!/ApplyMovieClass|MediaProbe.h|--inspect-media|SSDownload|StoreServices/.test(daemon));
assert(!native('daemon/entitlements.plist').includes('itunesstored.private'));
const photos = native('photos/AirTransferPhotos.m');
const shell = native('main.m');
assert(!info.includes('SBAppTags') && !info.includes('<string>hidden</string>'));
assert(!/SharedStream|photos\.request|HandlePhotosRequest/.test(photos + tweak + native('photos/Makefile')));
assert(photos.includes('InstallPhotosAppDeepLinkHooks();') && photos.includes('InstallVideosAppDeepLinkHooks();'));
assert(shell.includes('notify_post("com.local.airtransfer7.toggle")') && !shell.includes('AudioServicesPlaySystemSound'));
assert(!/1104|1105/.test(tweak));
assert(tweak.includes('LoadMaskedIconImage(gBadgePort > 0, orig)'));
const refresh = tweak.slice(tweak.indexOf('static void ReloadTransferIconFromModel'),tweak.indexOf('static int LivePort'));
assert(refresh.includes('expectedIconForDisplayIdentifier:kTransferBundleID'));
assert(refresh.includes('applicationIconForDisplayIdentifier:kTransferBundleID'));
assert(!refresh.includes('kPhotosSectionID'));
const launchHooks = tweak.slice(tweak.indexOf('static void hook_SBApplicationIcon_launchFromLocation'),tweak.indexOf('static BOOL IsNotificationCenterVisible'));
const getterStart = launchHooks.indexOf('static id hook_SBApplicationIcon_badgeNumberOrString');
const getterEnd = launchHooks.indexOf('static void hook_SBIconController_iconTapped');
assert(getterStart > 0 && getterEnd > getterStart);
const getter = launchHooks.slice(getterStart,getterEnd);
assert.match(getter, /if \(IsTransferIcon\(self\)\) \{\s*if \(gBadgePort <= 0\) return nil;/);
assert(tweak.includes('gStopPending = (nextState == 0);'));
assert(tweak.includes('gBadgePort = VisibleTransferPort(gBadgePort, gStopPending);'));
assert(tweak.includes('port = VisibleTransferPort(port, gStopPending);'));
assert(tweak.includes('if (gStopPending && syncVal != 0) return;'));
assert(tweak.includes('gStopPending = (requested == 0 && LivePort() != 0);'));
assert(native('tweak/PortBadge.h').includes('!stopping && livePort > 0 && livePort <= 65535 ? livePort : 0'));
assert(tweak.includes('if (!IsTransferApplication(app)) return;'));
assert(tweak.includes('SyncApplicationBadge(icon);'));
assert(tweak.includes('@"setBadge:"') && tweak.includes('method_getArgumentType(setter, 2'));
assert(tweak.includes('gBadgePort > 0 ? [NSString stringWithFormat:@"%d", gBadgePort] : nil'));
assert(!tweak.includes('gTransferView'));
assert(getter.includes('return [NSString stringWithFormat:@"%d", gBadgePort]'));
assert(getter.includes('orig_SBApplicationIcon_badgeNumberOrString(self, _cmd)'));
assert(!getter.includes('HandleAirTransferTweak'));
assert(!/UILabel|LayoutPort|SBIconView|ATBadge|badge-mode/.test(tweak));
assert(!/badge-mode|badge-choice|ATBadge/.test(daemon + read('assets/index.html')));
console.log('Native decimal badge PASS: live port on AirTransfer7 only, empty when stopped, original getter for other apps, no overlay');
assert(!launchHooks.includes('kPhotosSectionID'));
assert(launchHooks.includes('if (IsTransferIcon(icon))') && launchHooks.includes('HandleAirTransferTweak(icon);'));
assert(launchHooks.includes('orig_SBIconController_iconTapped(self, _cmd, iconView)'));
assert(tweak.includes('WaitForLocalPortAndOpenSafari(gToggleGeneration)'));
assert(daemon.includes('dispatch_source_set_cancel_handler(lsrc, ^{\n        close(fd);'));
assert(daemon.includes('if (weakSelf.listenFD == fd)') && daemon.includes('self.boundPort = 0;'));
console.log('Icon entry checks PASS: visible AirTransfer7, silent toggle, native Photos navigation, single port badge, listener ownership');
assert(movie.includes('@"IsPendingSync": @NO') && movie.includes('@"IsInMyLibrary": @YES'));
assert(!movie.includes('@"MediaKind":'));
assert(movie.includes("class_getInstanceMethod(library, @selector(notifyContentsDidChange)), 'v', 0)"));
assert(daemon.includes('home=%lu movies=%lu found=%d'));
assert(movie.includes('notifyLibraryImportDidFinish') && movie.includes('LastTrackPath()'));
assert(daemon.includes('newWithPersistentID:pid.longLongValue inLibrary:db') && daemon.includes('AuditLastTrack();'));
assert(daemon.includes('left.st_dev == right.st_dev && left.st_ino == right.st_ino'));
assert(daemon.includes('NSArray *all = [[MPMediaQuery new] items]') && daemon.includes('LogNewMedia(before, expectedPID, token)'));
assert(daemon.includes('!SameMovieFile(row[@"path"], path)) continue;'));
console.log('ML3 source checks passed: Home Video / Movie, contents notification, fixed Home Video classification, independent readback, delta, file identity and restart audit');
assert(!native('photos/AirTransferPhotos.m').includes('Poster probe'));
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
    notifyIos7UploadComplete(title:string, _body:string, _album:string, target:string, video:string){
      notifications.push([title,target,video].join('|'));
    },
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
  assert.deepEqual(notifications,result==='success'?['视频|videos|demo.mp4']:result==='fallback'?['照片|photos|']:[]);
  if(result==='wrong') assert.match(panels.at(-1)!,/无法确认/);
  if(result==='failed') assert.match(panels.at(-1)!,/失败 1/);
}
for(const result of ['success','failed','wrong','fallback']) exercise(result);
console.log('AirTransfer7 manifest + native source checks and browser queued / verified / failed / mismatched batch / Photos fallback passed');
