/* Reads the real HTML player. Does not write Media Session or change playback. */
(() => {
  'use strict';
  const documentID = crypto.randomUUID();
  const ids = new WeakMap();
  const waiting = new WeakSet();
  let serial = 0, selected = null, identity = '', artworkOwner = '';
  let priorArtwork = [], rejectedArtwork = new Set();
  let lastSent = 0, sequence = 0, suspended = false;
  const playing = v => v.isConnected && !v.paused && !v.ended;
  const httpURL = value => {
    try { if (!value) return ''; const u = new URL(value, document.baseURI); return /^https?:$/.test(u.protocol) ? u.href : ''; }
    catch { return ''; }
  };
  const meta = selector => document.querySelector(selector)?.content || '';
  function youtubeID() {
    const url = new URL(location.href);
    const host = url.hostname;
    const [kind, id] = url.pathname.split('/').slice(1);
    let videoID;
    if (host === 'youtu.be') videoID = kind;
    else if (/(^|\.)youtube(?:-nocookie)?\.com$/.test(host)) {
      videoID = ['shorts', 'embed', 'live'].includes(kind) ? id : url.searchParams.get('v');
    }
    return /^[\w-]{11}$/.test(videoID || '') ? videoID : '';
  }
  function artworkSources(player, metadata, videoID) {
    const urls = [...new Set([
      ...Array.from(metadata?.artwork || [], image => image.src),
      player.poster, meta('meta[property="og:image:secure_url"]'), meta('meta[property="og:image"]'),
      meta('meta[name="twitter:image"], meta[property="twitter:image"]')
    ].map(httpURL).filter(url => url && url.length <= 8192))];
    // YouTube can replace the player or blob while keeping the same video.
    // The ID in the thumbnail is stronger evidence than the element identity.
    const owner = videoID || identity;
    if (artworkOwner && artworkOwner !== owner) rejectedArtwork = new Set(priorArtwork);
    artworkOwner = owner;
    priorArtwork = urls;
    const candidates = urls.filter(url => {
      const thumbnail = videoID && url.match(/^https?:\/\/(?:[\w-]+\.)*ytimg\.com\/vi(?:_webp)?\/([^/]+)\//i);
      if (thumbnail) return thumbnail[1] === videoID;
      return !rejectedArtwork.has(url);
    });
    if (videoID) {
      const thumbnail = `https://i.ytimg.com/vi/${videoID}/hqdefault.jpg`;
      // Prefer the album art on YouTube Music, otherwise use the exact video.
      candidates.splice(location.hostname === 'music.youtube.com' ? 1 : 0, 0, thumbnail);
    }
    return [...new Set(candidates)].slice(0, 4);
  }
  function snapshot() {
    const videos = [...document.querySelectorAll('video, audio')];
    const video = (selected && playing(selected) ? selected : videos.find(playing)) || (selected?.isConnected && !selected.ended ? selected : null);
    if (!video) { selected = null; return null; }
    selected = video;
    if (!ids.has(video)) ids.set(video, {id: ++serial, source: '', object: video.srcObject, revision: 0});
    const state = ids.get(video);
    const source = video.currentSrc;
    // Initial resource selection ('' → URL) is not a video change: otherwise
    // its still-valid first cover would be rejected after loadedmetadata.
    if ((state.source && source && state.source !== source) || state.object !== video.srcObject) state.revision++;
    if (source) state.source = source;
    state.object = video.srcObject;
    identity = `${documentID}|${state.id}|${location.href}|${state.revision}`;
    const metadata = navigator.mediaSession?.metadata;
    const videoID = youtubeID();
    const artworkCandidates = artworkSources(video, metadata, videoID);
    const duration = Number.isFinite(video.duration) && video.duration > 0 ? video.duration : null;
    const elapsed = Number.isFinite(video.currentTime) && video.currentTime >= 0 ? video.currentTime : null;
    return {
      identity, visible: !document.hidden, title: String(metadata?.title || document.title || 'Video').slice(0, 1024),
      artist: String(metadata?.artist || '').slice(0, 1024), album: String(metadata?.album || '').slice(0, 1024),
      pageURL: location.href, artworkURL: artworkCandidates[0] || '', artworkCandidates, videoID, duration, elapsed,
      playbackRate: !video.seeking && !waiting.has(video) && Number.isFinite(video.playbackRate) && video.playbackRate > 0 ? video.playbackRate : 0,
      isPlaying: playing(video),
      sampledAt: Date.now() / 1000, sequence: ++sequence
    };
  }
  function report(force = false) {
    if (suspended || (!force && Date.now() - lastSent < 500)) return;
    lastSent = Date.now();
    browser.runtime.sendMessage({type: 'media', documentID, track: snapshot()}).catch(() => {});
  }
  for (const name of ['play', 'playing', 'pause', 'ended', 'emptied', 'loadedmetadata',
    'durationchange', 'seeking', 'seeked', 'ratechange', 'waiting', 'timeupdate']) {
    document.addEventListener(name, event => {
      const v = event.target;
      if (!(v instanceof HTMLMediaElement)) return;
      if (name === 'waiting') waiting.add(v);
      if (['playing', 'seeked', 'timeupdate'].includes(name)) waiting.delete(v);
      if (['play', 'playing'].includes(name)) selected = v;
      if (v === selected || playing(v)) report(name !== 'timeupdate');
    }, true);
  }
  browser.runtime.onMessage.addListener(message => {
    if (message.type === 'poll') report(true);
  });
  window.addEventListener('pagehide', () => {
    browser.runtime.sendMessage({type: 'media', documentID, track: null}).catch(() => {});
    suspended = true;
  });
  window.addEventListener('pageshow', () => { suspended = false; report(true); });
  report(true);
})();
