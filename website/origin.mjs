export default {
  fetch(request, env) {
    const url = new URL(request.url);
    if (url.hostname === 'relay.phillzou.workers.dev') {
      url.hostname = 'relaytodo.pages.dev';
      return Response.redirect(url.href, 308);
    }
    return env.ASSETS.fetch(request);
  },
};
