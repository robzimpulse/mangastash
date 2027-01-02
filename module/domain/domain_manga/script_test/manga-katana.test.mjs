/**
 * Behavioural-parity tests for the Manga Katana JS source script
 * (../assets/sources/manga-katana.js). Every case mirrors one expectation of the
 * Dart test ../test/mangakatana_source_external_test.dart with the SAME expected
 * values and fixtures ported verbatim to ./fixtures/manga-katana, with ONE
 * deliberate change (spec section 11): search cards no longer return `tags`,
 * because `div.item[data-genre]` holds numeric genre ids, never names (verified
 * live 2026-10-11), and ids must not be stored as tag names.
 *
 * How to run: `cd module/domain/domain_manga/script_test && npm ci && npm test`.
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { describe, test } from 'node:test';
import { fileURLToPath } from 'node:url';

import { headerTimeoutMs, loadSource, recordWaitFor, runBlank, runPage } from './lib/load_source.mjs';

const SCRIPT = 'manga-katana.js';
const fixture = (name) =>
  readFileSync(
    fileURLToPath(new URL(`./fixtures/manga-katana/${name}.html`, import.meta.url)),
    'utf8',
  );
const page = (fn, name, opts) => runPage(SCRIPT, fn, fixture(name), opts);

describe('identity', () => {
  test('header meta', () => {
    const { meta, source } = loadSource(SCRIPT);
    assert.equal(meta.id, 'manga-katana');
    assert.equal(meta.name, 'Manga Katana');
    assert.equal(meta.baseUrl, 'https://mangakatana.com');
    assert.equal(meta.iconUrl, 'https://mangakatana.com/favicon.ico');
    assert.equal(meta.version, 5);
    assert.equal(meta.contract, 1);
    assert.deepEqual(meta.hosts, ['mangakatana.com', 'mkcdn.mangakatana.com']);
    assert.deepEqual(meta.timeouts, { images: 30000 });
    assert.deepEqual(meta.filters, {
      orders: ['updatedAt', 'latestUploadedChapter', 'createdAt', 'title'],
      status: ['ongoing', 'completed', 'cancelled'],
      genres: 'many',
      genreModes: true,
      excludeGenres: true,
    });
    for (const fn of ['searchUrl', 'search', 'manga', 'chapters', 'images', 'tagsUrl', 'tags']) {
      assert.equal(typeof source[fn], 'function', fn);
    }
    // Optional: the series page itself carries the chapter list.
    assert.equal(source.chaptersUrl, undefined);
  });
});

describe('searchUrl', () => {
  test('maps title to root path and ignores page 1', async () => {
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { title: 'One Piece' }),
      'https://mangakatana.com/?search=One+Piece&search_by=m_name',
    );
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { title: 'One Piece', page: 1 }),
      'https://mangakatana.com/?search=One+Piece&search_by=m_name',
    );
  });

  test('maps page 2+ of a query to the paginated search route (#165)', async () => {
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { title: 'sword', page: 2 }),
      'https://mangakatana.com/page/2?search=sword&search_by=m_name',
    );
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { title: 'sword', page: 3 }),
      'https://mangakatana.com/page/3?search=sword&search_by=m_name',
    );
  });

  test('maps empty title to the homepage (search page is empty after JS)', async () => {
    assert.equal(await runBlank(SCRIPT, 'searchUrl', {}), 'https://mangakatana.com/');
    // SearchMangaParameter.toJson() sends null for absent fields.
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { title: null, page: 1 }),
      'https://mangakatana.com/',
    );
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { title: '', page: 1 }),
      'https://mangakatana.com/',
    );
  });

  test('maps page 2+ of an empty query to the /page/N route', async () => {
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { page: 2 }),
      'https://mangakatana.com/page/2',
    );
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { page: 7 }),
      'https://mangakatana.com/page/7',
    );
  });

  test('query is percent-encoded like Uri.encodeQueryComponent', async () => {
    assert.equal(
      await runBlank(SCRIPT, 'searchUrl', { title: "Tom & Jerry's (1+1)*!", page: 1 }),
      'https://mangakatana.com/?search=Tom+%26+Jerry%27s+%281%2B1%29%2A%21&search_by=m_name',
    );
  });
});

describe('searchUrl filters', () => {
  const url = (params) => runBlank(SCRIPT, 'searchUrl', params);
  const listing = (query, page = '') => `https://mangakatana.com/manga${page}?filter=1&${query}`;
  const action = 'include=action&include_mode=or&bookmark_opts=off&chapters=1&order=latest';

  test('a genre opens the filter listing, with its page path', async () => {
    assert.equal(await url({ includedTags: ['action'] }), listing(action));
    assert.equal(await url({ includedTags: ['action'], page: 2 }), listing(action, '/page/2'));
  });

  test('sends genres, mode, excluded genres, status and sort together', async () => {
    assert.equal(
      await url({
        includedTags: ['action', 'slice-of-life'],
        includedTagsMode: 'and',
        excludedTags: ['ecchi'],
        status: ['completed'],
        orders: { title: 'ascending' },
      }),
      listing(
        'include=action_slice-of-life&include_mode=and&exclude=ecchi' +
          '&bookmark_opts=off&chapters=1&order=az&status=2',
      ),
    );
  });

  test('an excluded genre alone opens the filter listing', async () => {
    assert.equal(
      await url({ excludedTags: ['ecchi'] }),
      listing('include_mode=or&exclude=ecchi&bookmark_opts=off&chapters=1&order=latest'),
    );
  });

  test('a genre with the default sort opens the filter listing', async () => {
    assert.equal(
      await url({ includedTags: ['action'], orders: { updatedAt: 'descending' } }),
      listing(action),
    );
  });

  test('genre ids are percent-encoded', async () => {
    assert.equal(
      await url({ includedTags: ['a&b'], excludedTags: ['c d'] }),
      listing(
        'include=a%26b&include_mode=or&exclude=c%20d&bookmark_opts=off&chapters=1&order=latest',
      ),
    );
  });

  test('a sort or a status alone opens the filter listing', async () => {
    const plain = 'include_mode=or&bookmark_opts=off&chapters=1';
    assert.equal(
      await url({ orders: { createdAt: 'descending' } }),
      listing(`${plain}&order=new`),
    );
    assert.equal(
      await url({ orders: { latestUploadedChapter: 'descending' } }),
      listing(`${plain}&order=latest`),
    );
    assert.equal(await url({ status: ['cancelled'] }), listing(`${plain}&order=latest&status=0`));
  });

  test('sends the first status that the site supports', async () => {
    assert.equal(
      await url({ status: ['hiatus', 'ongoing'] }),
      listing('include_mode=or&bookmark_opts=off&chapters=1&order=latest&status=1'),
    );
  });

  test('unsupported values and the default sort keep the homepage', async () => {
    for (const params of [
      { status: ['hiatus'] },
      { orders: { rating: 'descending' } },
      { orders: { updatedAt: 'descending' } },
      { includedTags: [], excludedTags: [], status: [], orders: {} },
    ]) {
      assert.equal(await url(params), 'https://mangakatana.com/', JSON.stringify(params));
      assert.equal(await url({ ...params, page: 2 }), 'https://mangakatana.com/page/2');
    }
  });

  test('a title search ignores the filters', async () => {
    assert.equal(
      await url({ title: 'solo', includedTags: ['action'], status: ['ongoing'] }),
      'https://mangakatana.com/?search=solo&search_by=m_name',
    );
  });
});

describe('search', () => {
  test('parses root-search .media template items', async () => {
    const { items } = await page('search', 'search-root');
    assert.equal(items.length, 1);
    assert.equal(items[0].title, 'One Piece');
    assert.equal(items[0].webUrl, 'https://mangakatana.com/manga/one-piece.49');
    assert.equal(items[0].coverUrl, 'https://mangakatana.com/imgs/cover/04e/01/dc9fd.jpg');
    assert.equal(items[0].status, 'Ongoing');
  });

  test('parses a result block with absolute webUrl', async () => {
    const { items } = await page('search', 'search');
    assert.equal(items.length, 1);
    assert.equal(items[0].title, 'One Piece');
    assert.equal(items[0].webUrl, 'https://mangakatana.com/manga/one-piece.123');
    assert.equal(items[0].coverUrl, 'https://mkcdn.mangakatana.com/cover/one-piece.jpg');
    assert.equal(items[0].status, 'Ongoing');
    // Behaviour change vs Dart (spec section 11): data-genre never reaches tags.
    assert.equal(items[0].tags, undefined);
  });

  test('numeric data-genre ids never reach tags', async () => {
    const { items } = await page('search', 'search-numeric-genre');
    assert.equal(items.length, 2);
    // ",14,15,2," (live shape) and "14,15,2" alike.
    assert.equal(items[0].tags, undefined);
    assert.equal(items[1].tags, undefined);
    assert.equal(items[1].title, 'Bleach');
    assert.ok(!JSON.stringify(items).includes('"14"'));
  });

  test('page 2 parses cards and reports the next page (review on #168)', async () => {
    const { items, hasNextPage } = await page('search', 'search-page-2');
    assert.equal(items.length, 1);
    assert.equal(items[0].title, 'Sword Master');
    assert.equal(items[0].webUrl, 'https://mangakatana.com/manga/sword-master.777');
    assert.equal(hasNextPage, true);
  });

  test('browse scopes cards to #book_list (ignores #hot_book sidebar)', async () => {
    const { items } = await page('search', 'browse');
    assert.equal(items.length, 1);
    assert.equal(items[0].title, 'Latest Manga');
  });

  test('hasNextPage true when the pagination nav has a next link', async () => {
    assert.equal((await page('search', 'browse')).hasNextPage, true);
  });

  test('hasNextPage false on the last page', async () => {
    assert.equal((await page('search', 'browse-last-page')).hasNextPage, false);
  });

  test('hasNextPage false when the page has no pagination nav', async () => {
    assert.equal((await page('search', 'search')).hasNextPage, false);
  });

  test('parses the cards of a filter (genre) listing', async () => {
    const { items, hasNextPage } = await page('search', 'genre');
    assert.deepEqual(
      items.map((item) => item.webUrl),
      [
        'https://mangakatana.com/manga/murim-login.24856',
        'https://mangakatana.com/manga/nageki-no-bourei-wa-intai-shitai-saijiyaku-hanta-ni-yoru-saikiyou-patei-ikusei-jutsu.23577',
      ],
    );
    assert.equal(items[0].title, 'Murim Login');
    assert.equal(items[0].coverUrl, 'https://mangakatana.com/imgs/cover/09c/19/e5874.jpg');
    assert.equal(hasNextPage, true);
  });

  // Cards cut from the live lists of 2027-01-02.
  test('reads every status, not only Ongoing (issue #365)', async () => {
    const { items } = await page('search', 'status');
    assert.deepEqual(
      items.map((item) => item.status),
      ['Completed', 'Cancelled', 'Ongoing'],
    );
  });

  test('a title search with one match gives the series page as one card', async () => {
    assert.deepEqual(await page('search', 'series-redirect'), {
      items: [
        {
          title: 'A Cool Girl and a 12cm Promise',
          coverUrl: 'https://mangakatana.com/imgs/cover/09c/25/30789.jpg',
          webUrl: 'https://mangakatana.com/manga/a-cool-girl-and-a-12cm-promise.27318',
          status: 'Ongoing',
        },
      ],
      hasNextPage: false,
    });
  });

  test('rejects a page without the list, so an empty answer is not cached', async () => {
    await assert.rejects(runPage(SCRIPT, 'search', '<html><body></body></html>'), /book_list/);
  });

  test('an empty list gives no items', async () => {
    const { items } = await runPage(SCRIPT, 'search', '<div id="book_list"></div>');
    assert.deepEqual(items, []);
  });
});

describe('manga (detail)', () => {
  test('parses series page', async () => {
    const manga = await page('manga', 'detail');
    assert.equal(manga.title, 'One Piece');
    assert.equal(manga.author, 'ODA Eiichiro');
    assert.equal(manga.status, 'Ongoing');
    assert.equal(
      manga.description,
      'Monkey D. Luffy sets sail to find the One Piece in a pirate adventure.',
    );
    assert.deepEqual(manga.tags, ['Action', 'Adventure']);
  });

  test('parses the live d-row-small rows with absolute genre hrefs (#164)', async () => {
    const manga = await page('manga', 'detail-live');
    assert.equal(manga.title, 'A Cool Girl and a 12cm Promise');
    assert.equal(manga.author, 'Ziki Masaya');
    assert.equal(manga.status, 'Ongoing');
    // The navbar genre dropdown (plain <li>) must not leak into the tags.
    assert.deepEqual(manga.tags, ['Comedy', 'Romance', 'Slice of Life']);
    assert.equal(manga.description, 'A cool girl story.');
  });

  // Live 2026-12: every div.wrap_img of a series page belongs to a related
  // manga and its <img> carries a 1x1 data: placeholder in `src` (issue #195).
  test('cover comes from div.cover, not from a related card', async () => {
    const manga = await page('manga', 'detail-cover');
    assert.equal(manga.title, 'Absolute Regression');
    assert.equal(manga.coverUrl, 'https://mangakatana.com/imgs/cover/09c/25/9fe60.jpg');
  });

  test('without div.cover the cover prefers data-src, then src, of the wrap_img image', async () => {
    const withData =
      '<div class="wrap_img"><img data-src="https://mkcdn.mangakatana.com/c.jpg" src="/x.jpg"></div>';
    assert.equal(
      (await runPage(SCRIPT, 'manga', withData)).coverUrl,
      'https://mkcdn.mangakatana.com/c.jpg',
    );
    const srcOnly = '<div class="wrap_img"><img src="/imgs/cover/y.jpg"></div>';
    assert.equal(
      (await runPage(SCRIPT, 'manga', srcOnly)).coverUrl,
      'https://mangakatana.com/imgs/cover/y.jpg',
    );
    assert.equal((await page('manga', 'detail')).coverUrl ?? null, null);
  });
});

describe('chapters', () => {
  test('parses table rows in order', async () => {
    const chapters = await page('chapters', 'detail');
    assert.equal(chapters.length, 2);
    assert.equal(chapters[0].title, 'Chapter 1040');
    assert.equal(chapters[0].chapter, '1040');
    assert.equal(chapters[0].webUrl, 'https://mangakatana.com/manga/one-piece.123/c1040');
    assert.equal(chapters[0].publishAt, 'August 7, 2026');
    assert.equal(chapters[0].readableAt, 'August 7, 2026');
    assert.equal(chapters[1].chapter, '1039');
  });

  test('chapter number falls back to the last word, keeps decimals', async () => {
    const html = `<table>
      <tr><td><div class="chapter"><a href="/manga/x.1/c12.5">Ch 12.5 extra</a></div></td></tr>
      <tr><td><div class="chapter"><a href="/manga/x.1/special">Special Edition</a></div></td></tr>
    </table>`;
    const chapters = await runPage(SCRIPT, 'chapters', html);
    assert.equal(chapters[0].chapter, '12.5');
    assert.equal(chapters[0].webUrl, 'https://mangakatana.com/manga/x.1/c12.5');
    assert.equal(chapters[1].chapter, 'Edition');
  });
});

test('an empty data-src falls back to src', async () => {
  const img = '<img data-src="" src="/c.jpg">';
  const card = `<div id="book_list"><div class="item" data-id="1">
    ${img}<h3 class="title"><a href="/manga/a">A</a></h3></div></div>`;
  const { items } = await runPage(SCRIPT, 'search', card);
  assert.equal(items[0].coverUrl, 'https://mangakatana.com/c.jpg');

  const detail = `<div class="wrap_img">${img}</div>`;
  const manga = await runPage(SCRIPT, 'manga', detail);
  assert.equal(manga.coverUrl, 'https://mangakatana.com/c.jpg');
});

describe('reader', () => {
  test('parses data-srcs and drops unresolved placeholders', async () => {
    const images = await page('images', 'reader');
    assert.deepEqual(images, [
      'https://mkcdn.mangakatana.com/manga/one-piece.123/1040/1.jpg',
      'https://mkcdn.mangakatana.com/manga/one-piece.123/1040/2.jpg',
    ]);
  });

  test('copies the inline thzq array into the data-src placeholders', async () => {
    // The page declares `var thzq = [...]` inline; the reader <img>s only carry
    // data-src="#" placeholders (the Dart source injected a script for this).
    const html = `<div id="imgs">
      <div class="wrap_img"><img data-src="#"></div>
      <div class="wrap_img"><img data-src="#"></div>
      <div class="wrap_img"><img data-src="#"></div>
    </div>`;
    globalThis.thzq = [
      'https://mkcdn.mangakatana.com/a/1.jpg',
      'https://mkcdn.mangakatana.com/a/2.jpg',
    ];
    try {
      assert.deepEqual(await runPage(SCRIPT, 'images', html), [
        'https://mkcdn.mangakatana.com/a/1.jpg',
        'https://mkcdn.mangakatana.com/a/2.jpg',
      ]);
    } finally {
      delete globalThis.thzq;
    }
  });

  test('blank reader images are dropped', async () => {
    const html = `<div id="imgs"><div class="wrap_img">
      <img data-src="https://mkcdn.mangakatana.com/1.jpg">
      <img data-src=" ">
      <img data-src="https://mkcdn.mangakatana.com/2.jpg"></div></div>`;
    assert.deepEqual(await runPage(SCRIPT, 'images', html), [
      'https://mkcdn.mangakatana.com/1.jpg',
      'https://mkcdn.mangakatana.com/2.jpg',
    ]);
  });

  test('rejects with waitFor timeout when the reader images never appear', async () => {
    await assert.rejects(
      runPage(SCRIPT, 'images', '<html><body></body></html>', { waitTimeoutMs: 150 }),
      /waitFor timed out: #imgs \.wrap_img img/,
    );
  });
});

describe('tags', () => {
  test('parses genre index links', async () => {
    const tags = await page('tags', 'genres');
    assert.equal(tags.length, 3);
    assert.equal(tags[0].id, 'action');
    assert.equal(tags[0].name, 'Action');
    assert.deepEqual(tags[2], { id: 'comedy', name: 'Comedy' });
  });

  test('dedupes by name (last slug wins) and skips blank names', async () => {
    const html = `<a href="/genre/action">Action</a><a href="/genre/action-2/">Action</a>
      <a href="/genre/slice-of-life">Slice of Life</a><a href="/genre/empty"> </a>`;
    assert.deepEqual(await runPage(SCRIPT, 'tags', html), [
      { id: 'action-2', name: 'Action' },
      { id: 'slice-of-life', name: 'Slice of Life' },
    ]);
  });

  test('throws on a page without a genre link', async () => {
    await assert.rejects(runPage(SCRIPT, 'tags', '<html><body></body></html>'), {
      message: /Genre list not found/,
    });
  });

  test('tagsUrl is null: genres come from the page searchUrl already opens', async () => {
    assert.equal(await runBlank(SCRIPT, 'tagsUrl'), null);
  });
});

describe('readiness budgets', () => {
  // The wait must end BEFORE the runner's own timeout (header timeout), or a
  // stale selector yields the generic runner timeout with no page HTML instead
  // of the clean `waitFor timed out: <selector>` error.
  test('images waits 3000 ms less than the header timeouts.images', async () => {
    const { meta } = loadSource(SCRIPT);
    const calls = await recordWaitFor(SCRIPT, 'images');
    assert.deepEqual(calls, [['#imgs .wrap_img img', 27000]]);
    assert.ok(calls[0][1] < headerTimeoutMs(meta, 'images'));
    assert.equal(meta.timeouts.images, 30000);
  });
});
