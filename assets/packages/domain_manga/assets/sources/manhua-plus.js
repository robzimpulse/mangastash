// ==MangaStashSource==
// {
//   "id": "manhua-plus",
//   "name": "Manhua Plus",
//   "baseUrl": "https://manhuaplus.com",
//   "iconUrl": "https://manhuaplus.com/wp-content/uploads/2020/07/cropped-manhua-vuong-den-1-192x192.jpg",
//   "version": 7,
//   "contract": 1,
//   "hosts": ["manhuaplus.com", "cdn.mhpcdn.com", "cdn.manhuaplus.com"],
//   "timeouts": { "chapters": 60000, "images": 30000 },
//   "filters": {
//     "orders": [
//       "updatedAt",
//       "latestUploadedChapter",
//       "createdAt",
//       "title",
//       "rating",
//       "followedCount"
//     ],
//     "genres": "one"
//   }
// }
// ==/MangaStashSource==

/**
 * Manhua Plus source script (contract 1) - behavioural port of the former Dart
 * ManhuaPlusSourceExternal. Purpose: tells the app how to build browse/search
 * URLs and how to read manhuaplus.com's pages. The site runs the Madara
 * WordPress theme and is fully server-rendered, so every page function parses
 * the DOM directly; lazyload images carry their address in `data-src`, which
 * `firstFilled` reads before `src`.
 *
 * How to use: the app evaluates this file and calls the functions of `source`
 * (`ctx` is always the LAST argument; see core_network/assets/source_ctx.js for
 * ctx.sleep / ctx.waitFor / ctx.absUrl / ctx.searchTerm). Edit selectors here
 * when the site is redesigned; prefer row classes and href shapes over layout.
 * Tests: module/domain/domain_manga/script_test (`npm ci && npm test`),
 * fixtures in script_test/fixtures/manhua-plus.
 *
 * Differences from the Dart source (all deliberate):
 *  - No waitFor anywhere: Dart declared no readyWhenSelectors, so `images`
 *    returns [] when `div.reading-content` exists with no images yet (issue
 *    #247: Retry, not Fix source) and throws when `div.reading-content` is
 *    missing (broken selector → Fix source). The 30 s budget lives in the
 *    header `timeouts.images`, matching Dart's reader timeout.
 *    `timeouts.chapters` is 60 s because a long series page is huge (Martial
 *    Peak: 1.27 MB, 3,391 rows) and DOMContentLoaded waits for the 22 blocking
 *    scripts at the end of its body; the default 15 s timed out on an Android
 *    emulator (issue #240).
 *  - URLs are resolved with ctx.absUrl (WHATWG URL against baseUrl) rather than
 *    Dart's startsWith('http') / '//' / '/' prefix rules; same result for all
 *    shapes the site emits, and it also trims the stray whitespace Madara puts
 *    around lazyload `data-src` values. Cover URLs are absolutized too (Dart
 *    returned them raw).
 *  - Reader `<img>`s without an address are dropped (Dart kept empty strings).
 *  - Chapter rows without an <a> are skipped (Dart emitted an all-null row).
 */
const source = {
  // Helper, not called by the app: the first non-blank address of a lazy-loaded
  // <img> (or of no image at all). An empty data-src must not hide a good src.
  firstFilled(img) {
    const values = [img?.getAttribute('data-src'), img?.getAttribute('src')];
    return values.find((value) => (value ?? '').trim() !== '') ?? null;
  },

  // params = SearchMangaParameter.toJson(); absent fields arrive as null.
  // Browse (empty title) must hit the homepage: `?s=` renders WordPress's "You
  // searched for" page with zero cards, while the homepage (and /page/N/) lists
  // manga in div.page-item-detail / div.slider__item cards. A query needs
  // post_type=wp-manga: without it the page shows widgets, no matches (#195).
  // Without a title, a genre (only the first) or a sort other than the default
  // opens /manga-genre/{slug}/ or /manga/ with ?m_orderby= (#325). These listing
  // routes take no status and no excluded genres, and the title search ignores
  // genres.
  searchUrl(params, ctx) {
    // Same output as Dart's Uri.encodeQueryComponent: everything except
    // A-Z a-z 0-9 - . _ ~ is percent-encoded, a space becomes '+'.
    const q = encodeURIComponent(params.title ?? '')
      .replace(/[!'()*]/g, (c) => '%' + c.charCodeAt(0).toString(16).toUpperCase())
      .replace(/%20/g, '+');
    const page = params.page ?? 1;
    if (q === '') {
      const sorts = {
        updatedAt: 'latest',
        latestUploadedChapter: 'latest',
        createdAt: 'new-manga',
        title: 'alphabet',
        rating: 'rating',
        followedCount: 'views',
      };
      const genre = params.includedTags?.[0];
      const key = Object.keys(params.orders ?? {})[0];
      const sort = sorts[key];
      const paged = page > 1 ? `page/${page}/` : '';
      if (genre === undefined && (sort === undefined || key === 'updatedAt')) {
        return `https://manhuaplus.com/${paged}`;
      }
      const path =
        genre === undefined ? 'manga/' : `manga-genre/${encodeURIComponent(genre)}/`;
      return `https://manhuaplus.com/${path}${paged}?m_orderby=${sort ?? 'latest'}`;
    }
    return page > 1
      ? `https://manhuaplus.com/page/${page}/?s=${q}&post_type=wp-manga`
      : `https://manhuaplus.com/?s=${q}&post_type=wp-manga`;
  },

  // Three card templates, deduped by raw href (first wins): slider cards
  // (div.slider__item > div.item__wrap), archive cards (div.page-item-detail,
  // which has no `.manga` class on this theme) and search result rows
  // (div.c-tabs-item__content).
  search(doc, ctx) {
    const items = [];
    const seen = new Set();

    for (const item of doc.querySelectorAll('div.slider__item div.item__wrap')) {
      const link =
        item.querySelector('div.post-title h4 a') ?? item.querySelector('a[href*="/manga/"]');
      if (link === null) continue;
      const href = link.getAttribute('href');
      if (href === null || seen.has(href)) continue;
      seen.add(href);
      const cover = item.querySelector('div.slider__thumb img');
      items.push({
        title: link.textContent.trim(),
        coverUrl: ctx.absUrl(source.firstFilled(cover)),
        webUrl: ctx.absUrl(href),
      });
    }

    for (const item of doc.querySelectorAll('div.page-item-detail')) {
      const link =
        item.querySelector('div.item-summary div.post-title h4 a') ??
        item.querySelector('div.item-thumb a[title]');
      if (link === null) continue;
      const href = link.getAttribute('href');
      if (href === null || seen.has(href)) continue;
      seen.add(href);
      const cover = item.querySelector('div.item-thumb img');
      items.push({
        title: (link.getAttribute('title') ?? link.textContent).trim(),
        coverUrl: ctx.absUrl(source.firstFilled(cover)),
        webUrl: ctx.absUrl(href),
      });
    }

    for (const item of doc.querySelectorAll('div.c-tabs-item__content')) {
      const link = item.querySelector('div.post-title a');
      if (link === null) continue;
      const href = link.getAttribute('href');
      if (href === null || seen.has(href)) continue;
      seen.add(href);
      const cover = item.querySelector('div.tab-thumb img');
      items.push({
        title: link.textContent.trim(),
        coverUrl: ctx.absUrl(source.firstFilled(cover)),
        webUrl: ctx.absUrl(href),
      });
    }

    // Madara pagination: the wp-pagenavi `a.nextpostslink` the site renders
    // (issue #195), a `.next` link, or `a.next.page-numbers`.
    const hasNextPage =
      doc.querySelector('a.nextpostslink') !== null ||
      doc.querySelector('a.next.page-numbers') !== null ||
      doc.querySelector('.wp-pagenavi .next') !== null;
    return { items, hasNextPage };
  },

  // Title comes from the h1 with Madara badge spans ("New", "Hot") removed;
  // info rows are div.post-content_item blocks keyed by their heading label.
  manga(doc, ctx) {
    const rowValue = (label) => {
      for (const row of doc.querySelectorAll('div.post-content_item')) {
        const heading = row.querySelector('.summary-heading, h5')?.textContent.trim();
        if (heading === undefined || !heading.includes(label)) continue;
        const values = row.querySelectorAll('.summary-content');
        return values.length === 0 ? null : values[values.length - 1].textContent.trim();
      }
      return null;
    };
    const h1 = doc.querySelector('h1');
    let title = null;
    if (h1 !== null) {
      const clone = h1.cloneNode(true);
      clone.querySelectorAll('.manga-title-badges').forEach((badge) => badge.remove());
      title = clone.textContent.trim();
    }
    const cover = doc.querySelector('div.tab-summary img');

    return {
      title,
      author: doc.querySelector('div.author-content a')?.textContent.trim() ?? null,
      description:
        doc.querySelector('div.description-summary')?.textContent.trim() ??
        doc.querySelector('div.summary__content p')?.textContent.trim() ??
        null,
      status: rowValue('Status'),
      tags: [...doc.querySelectorAll('div.genres-content a')]
        .map((a) => a.textContent.trim())
        .filter((text) => text !== ''),
      coverUrl: ctx.absUrl(source.firstFilled(cover)),
    };
  },

  // No chaptersUrl: the series page itself carries the full chapter list.
  chapters(doc, ctx) {
    const chapters = [];
    for (const row of doc.querySelectorAll('li.wp-manga-chapter')) {
      const link = row.querySelector('a');
      if (link === null) continue;
      const title = link.textContent.trim();
      const date = row.querySelector('span.chapter-release-date i')?.textContent.trim() ?? null;
      const words = title.split(' ');
      chapters.push({
        title,
        // First numeric run ("1100" from "Chapter 1100"), else the last word.
        chapter: title.match(/\d+(\.\d+)?/)?.[0] ?? words[words.length - 1],
        webUrl: ctx.absUrl(link.getAttribute('href')),
        readableAt: date,
        publishAt: date,
      });
    }
    return chapters;
  },

  // Reader <img>s lazy-load: the real URL sits in `data-src` with an empty or
  // placeholder `src`, so data-src wins unless it is blank.
  async images(doc, ctx) {
    if (doc.querySelector('div.reading-content') === null) {
      throw new Error('Reader container not found: div.reading-content');
    }
    return [...doc.querySelectorAll('div.reading-content img')]
      .map((img) => ctx.absUrl(source.firstFilled(img)))
      .filter((src) => src !== null);
  },

  // The homepage menu misses some genres (Action, Comedy, Drama, ...); the
  // /manga/ listing has all of them.
  tagsUrl(ctx) {
    return 'https://manhuaplus.com/manga/';
  },

  // Genres appear as <a href=".../manga-genre/{slug}/"> links; any such link is
  // a valid tag. The listing adds the number of titles (span.count), which is
  // not part of the name. Deduped by name (the last slug seen wins). A page
  // without a genre link throws, so an empty list is not kept.
  tags(doc, ctx) {
    const byName = new Map();
    for (const link of doc.querySelectorAll('a[href*="/manga-genre/"]')) {
      const label = link.cloneNode(true);
      label.querySelectorAll('span.count').forEach((count) => count.remove());
      const name = label.textContent.trim();
      if (name === '') continue;
      const slugs = (link.getAttribute('href') ?? '').split('/').filter((s) => s !== '');
      byName.set(name, slugs[slugs.length - 1] ?? name.toLowerCase());
    }
    if (byName.size === 0) {
      throw new Error('Genre list not found: a[href*="/manga-genre/"]');
    }
    return [...byName].map(([name, id]) => ({ id, name }));
  },
};
