/// Asks macOS what is playing. Since version 15.4 macOS answers only to its own programs, so `osascript`, which is
/// on every Mac, asks in place of the app. It only reads: the commands go straight from the app.
let nowPlayingScript = """
function run() {
  $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
  const request = $.NSClassFromString('MRNowPlayingRequest');
  if (request.isNil()) throw new Error('unavailable');
  const item = request.localNowPlayingItem, player = request.localNowPlayingPlayerPath;
  if (item.isNil() || player.isNil() || player.client.isNil()) return JSON.stringify({nothing: true});
  const info = item.nowPlayingInfo, client = player.client;
  const value = (name) => {
    const found = info.isNil() ? info : info.objectForKey('kMRMediaRemoteNowPlayingInfo' + name);
    return found.isNil() ? undefined : ObjC.unwrap(found);
  };
  const number = (name) => { const found = Number(value(name)); return isFinite(found) ? found : undefined; };
  const text = (found) => found.isNil() ? undefined : ObjC.unwrap(found);
  const time = value('Timestamp');
  return JSON.stringify({
    app: text(client.parentApplicationBundleIdentifier) || text(client.bundleIdentifier), name: text(client.displayName),
    title: value('Title'), artist: value('Artist'), album: value('Album'), playing: Boolean(request.localIsPlaying),
    duration: number('Duration'), elapsed: number('ElapsedTime'), rate: number('PlaybackRate'),
    time: time instanceof Date ? time.getTime() / 1000 : undefined
  });
}
"""
