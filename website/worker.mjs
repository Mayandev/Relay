const actions = new Set([
  'download_arm64', 'download_intel', 'github', 'release',
  'preview_dark', 'preview_light', 'preview_pin',
  'workflow_waiting', 'workflow_failed', 'workflow_merged',
]);
const languages = new Set(['zh-Hans', 'zh-Hant', 'en', 'ja']);

export default {
  fetch(request, env) {
    const url = new URL(request.url);
    if (!url.pathname.startsWith('/events/')) {
      return env.SITE.fetch(request);
    }
    const path = url.pathname.split('/');
    const [, route, action, language] = path;
    if (route !== 'events' || path.length !== 4 || !actions.has(action) || !languages.has(language)) {
      return new Response('Not found', { status: 404 });
    }
    if (request.method !== 'POST') {
      return new Response(null, { status: 405, headers: { Allow: 'POST' } });
    }
    if (request.headers.get('Origin') !== url.origin) {
      return new Response(null, { status: 403 });
    }
    env.EVENTS.writeDataPoint({ indexes: [action], blobs: [action, language] });
    return new Response(null, { status: 204 });
  },
};
