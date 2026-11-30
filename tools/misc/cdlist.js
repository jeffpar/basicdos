#!/usr/bin/env node
/**
 * Builds the lists of CD-ROM images that the CD-ROM machines offer: machines/pcx86/discs.json, whose menus (see
 * DiskMenu in machines/pcx86/modules/v2/diskmenu.js) are "PCjs" (discs/pcjs.json, the discs that PCjs hosts) and
 * "Internet Archive" (discs/internet-archive.json, whose menus are the lists in discs/internet-archive, one per
 * category in CATEGORIES); _includes/machine.html gives every ATAPI drive discs.json as its "discs" setting.
 *
 * Usage: node tools/misc/cdlist.js [--cache=folder] [--max=n] [--list] [--regroup]
 *
 * Candidates come from archive.org's Shareware CD-ROMs collection (cdbbsarchive) and the CD-ROM Images collection
 * (cdromimages) items whose titles look like shareware, developer, or magazine discs (see KEEP), published from 1985
 * through 1999.  A candidate is listed only if:
 *
 *   - it has an ISO image (a .iso, .cdr, or .img file, the names the drive reads by Range requests) of at most
 *     900Mb, whose sector 16 is an ISO 9660 or High Sierra primary volume descriptor with 512-byte, 1K, or 2K logical
 *     blocks (which rules out raw 2352-byte images, diskette images, and HFS-only Mac discs);
 *   - its title isn't in a category we skip (see SKIP: other platforms, operating systems, commercial games, other
 *     languages, and adult discs), it isn't a commercial title named like "Title_1995_Publisher" (see COMMERCIAL)
 *     unless its title says it's shareware, a developer disc, etc (see STRONG), and it isn't in EXCLUDE;
 *   - its month and year of publication are known: from the title (eg, "Aug 1994"), else the item's date (unless
 *     it's January 1st, which usually means just a year), else the volume's creation date, if that's in the item's
 *     year (or the year before).
 *
 * The most-downloaded candidates are listed (one disc per item, and one per name and date or image size, plus
 * every entry in INCLUDE; an item with several images gets its first, as "Disc 1"), up to --max
 * (default 990, so the whole list, with the PCjs discs, stays under 1000), each named "name (Month Year)", and
 * sorted by name, in the list of the first category in CATEGORIES whose pattern matches the name, or else in
 * one of the SHAREWARE lists, by year.  Each Internet Archive path is written as "ia:identifier/file.iso"; the HDC
 * replaces "ia:" with the CORS proxy's archive.org download prefix (see tools/cdproxy), which it gets from the
 * disc list's "Remote Disc" option.
 *
 * Search results, item metadata, and volume descriptors are cached in the --cache folder (default
 * tools/pc/disks/tmp-cdlist), so a rerun only fetches what's missing; delete the folder to start over.
 * --list prints the selected discs with their download counts and date sources instead of writing the lists.
 *
 * --regroup rewrites the lists with the discs they already have (without fetching anything), after a change to
 * CATEGORIES or SHAREWARE.
 */

import fs from "fs";
import path from "path";
import { fileURLToPath } from "url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const DISCS = path.join(ROOT, "machines/pcx86/discs.json");
const DISCS_DIR = path.join(ROOT, "machines/pcx86/discs");
const IA_DIR = path.join(DISCS_DIR, "internet-archive");
const args = Object.fromEntries(process.argv.slice(2).map((arg) => {
    let m = arg.match(/^--([^=]+)(?:=(.*))?$/);
    return m ? [m[1], m[2] ?? true] : [arg, true];
}));
const CACHE = path.resolve(args.cache || path.join(ROOT, "tools/pc/disks/tmp-cdlist"));
const MAX = +(args.max || 990);

/**
 * Discs that PCjs hosts (in 32K chunk folders), which are listed in discs/pcjs.json.
 */
const PCJS = {
    "https://cds005.pcjs.org/microsoft/reference/Bookshelf-Windows-1991/cdrom": "Microsoft Bookshelf for Windows (1991)",
    "https://cds002.pcjs.org/microsoft/tools/MSPL10/cdrom": "Microsoft Programmer's Library 1.0 (1988)",
    "https://cds001.pcjs.org/microsoft/games/Pandoras-Box/cdrom": "Pandora's Box (1999)",
    "https://cds002.pcjs.org/others/misc/DKMMTWTW/cdrom": "The Way Things Work (1994)"
};

/**
 * The Internet Archive disc lists, each [title, file, rank, pattern], in the order they're listed; a disc goes in
 * the list of the lowest-ranked category whose pattern matches its name, or else in the SHAREWARE list for its
 * year (most of those discs are general shareware collections), and the null entry is where those are listed.
 */
const CATEGORIES = [
    ["Archives and BBS Collections", "archives.json", 1, /simtel|garbo|\bcica\b|hobbes|night owl|pc-?sig|\bpsl\b|\bbbs\b|archive|ftp|mirror|walnut creek|wildcat|usenet/i],
    ["Business and Home", "business.json", 11, /business|office|presentation|financ|\btax|home|database|word ?process|publish|needle|recipe|cook|genealog|filemaker|accounting|legal|real estate|personal|desktop library/i],
    ["Doom, Quake and Duke Nukem", "doom.json", 6, /doom|quake|duke|nukem|heretic|hexen|d!zone|\bwads?\b|deathmatch|\bblood\b|levels|nuke it|wolfenstein/i],
    ["Education and Reference", "education.json", 10, /educat|edutain|learn|kids?\b|child|junior|school|math|french|spanish|dictionar|languag|reference|encyclop|\btexts?\b|book|literat|gutenberg|bible|christian|libris|science|space|nasa|astronom|planets|medic|health|weather|histor|legend|geograph|travel|world of|tutor|typing|aeronaut|noaa|government|law\b|court|birds|ufo|safari/i],
    ["Games", "games.json", 7, /game|descent|arcade|blake stone|\bplay|puzzle|casino|chess|diablo|jackrabbit|worms|warcraft|horde|tetri|brain ?teas|battle|dominator|\bfun\b|entertain|gunship|adventure|strategy|simulat|sports|pinball|trek|\bwar\b|flight|jongg|detective|tactical|tekwar|distraction/i],
    ["Graphics, Clip Art and Fonts", "graphics.json", 8, /\bgifs?\b|clip|klips|graphic|image|photo|picture|font|\bart\b|artworks|artisan|anim|\b3d\b|texture|fractal|ray ?trac|morph|backdrop|cartoon|animals|themes|screen ?saver|screenware|wallpaper|stock|visual|bitmap|icons?\b|\bjpe?g|vga series|hyperbrush|movies|video/i],
    ["Internet and Communications", "internet.json", 12, /internet|\bweb\b|www|html|\bnet\b|network|modem|\bcomm?\b|ham\b|radio|antenna|telecom|\bfax|e-?mail|cyber|online|mailbox|pcbfiles/i],
    ["Magazines and Cover Discs", "magazines.json", 3, /magazine|cover|gamer|\bpc (plus|format|world|answers|zone|review|home|pro|power|mag)|byte|dobb|monthly|quarterly|cd-?rom today|issue|dispatch|netnews|newsletter|journal|episode/i],
    ["OS/2", "os2.json", 2, /\bos\/?2\b/i],
    ["Programming", "programming.json", 4, /program|develop|source|\bmsdn\b|technet|\bada\b|djgpp|c\+\+|c users|pascal|assembl|visual basic|clipper|toolkit|\bsdk\b|\bactor\b|engineer|\bcode\b|compiler|delphi|\bjava\b|hacker/i],
    ["Shareware Collections", null],
    ["Sound and Music", "sound.json", 9, /sound|music|midi|\bwav|\bmods?\b|audio|\bvoc\b|melod|sample|gravis/i],
    ["Utilities", "utilities.json", 13, /util|virus|vaccine|security|backup|disk|tools?\b|system|ups\b|emulat|technician|power dos/i],
    ["Windows", "windows.json", 5, /windows|\bwin ?(3|95|nt)|windoware|winbox|\bwin\b/i]
];

/**
 * The lists of the discs that no CATEGORIES pattern matches, each [title, file, last year].
 */
const SHAREWARE = [
    ["Shareware Collections (1985-1993)", "shareware-1993.json", 1993],
    ["Shareware Collections (1994-1995)", "shareware-1995.json", 1995],
    ["Shareware Collections (1996-1999)", "shareware-1999.json", 9999]
];

/**
 * Items that are always listed (with names of our choosing, or null to use the cleaned-up title), whatever
 * their downloads or categories.
 */
const INCLUDE = {
    "Simtel_20_MSDOS_Archive_Walnut_Creek_December_1992": "Simtel20 MS-DOS Archive",
    "CDRM-1117050": "Microsoft Developer Network",
    "cdrom-pslmonthly199309": "PsL Monthly Shareware",
    "ms-technet-tncd1-9612": "Microsoft TechNet"
};

/**
 * Items that are never listed (eg, duplicates that the name check misses, or discs that are mostly unusable).
 */
const EXCLUDE = new Set([
]);

/**
 * Better names for items whose cleaned-up titles aren't good enough.
 */
const NAMES = {
};

const KEEP = /sharewar|freeware|public domain|\bpd\b|\bbbs\b|simtel|garbo|cica|walnut creek|source code|programmer|developer|\bmsdn\b|technet|cover ?(cd|disc|disk)|magazine|\bpc (plus|format|magazine|world|answers|zone|gamer|review|home|pro|power)\b|\bbyte\b|dr\.? dobb|\bc users\b|collection|archive|library|sampler|compilation|\bgifs?\b|clip ?art|fonts?\b|doom|levels|utilities|toolkit|\bham\b|demo ?(cd|disc|scene)|demoscene|hobbes|\bos\/2\b|texts?\b|internet|\bcd-?rom (today|monthly|world)|monthly|quarterly|volume|\bvol\b/i;
const STRONG = /sharewar|freeware|public domain|walnut creek|simtel|cica|garbo|night owl|pc-?sig|\bpsl\b|dobb|source code|\bmsdn\b|technet|developer/i;
const SKIP = new RegExp([
    // other platforms (and operating systems, drivers, and online services)
    /aminet|amiga|\baga\b|17 ?bit|almathera|ten on ten|fish|cdpd|maxon|lsd compendium|sentimental wings|fresh fonts/,
    /licenceware|pandora's cd|magic illusions|scene 96|euroscene|meeting pearls|risc ?os|riscafe|\bpdcd\b|acorn/,
    /apdl|arm club|\bpalm\b|nokia|printer software|openview/,
    /archimedes|linux|bsd|csrg|slackware|red ?hat|debian|suse|unix|x11r|\bgnu\b|sys v|solaris|mac ?os|macintosh/,
    /apple|cd32|atari|commodore|sega|saturn|dreamcast|playstation|psx|\bps1\b|3do|\bcd-?i\b|fm towns|pc-?98/,
    /x68000|redump|nintendo|neo ?geo|jaguar|pippin|palm pilot|\bpda\b|windows (95|98|me|nt|2000|xp|3\.1 iso)/,
    /win(95|98|nt|2k|xp) (install|setup|cd)|ms-?dos \d|pc-?dos \d|os\/2 warp \d|millennium developer|recovery/,
    /restore|drivers?\b|soundcard|service pack|\bbeta\b|build \d|msdn subscription|internet explorer|netscape/,
    /worldnet|earthlink|prodigy|compuserve|\baol\b|\bmsn\b|netcom|oracle|phone ?book|households|businesses/,
    // commercial games (whose publishers' discs would otherwise slip through)
    /sierra|lucasarts|activision|infogrames|megamedia|megapak|blue byte|mindscape|microprose|electronic arts/,
    /gt interactive|virgin interactive|eidos/,
    // other languages
    /\bnr\.?\s*\d|\bvon\b|\bund\b|spiele|verlag|werkzeuge|interactivo|coleccion|\bunivers\b|paralleles|photoarchiv/,
    /data becker|snelle|cathedrale|manoir|mikrobitti|\bhij\b|\bmodul\b|szene|\bzwo\b|premier choix|\bhun\b/,
    /japanese|sailor moon|kirameki|german|interaktief/,
    // adult discs
    /sex|xxx|erotic|eroge|\badult|nude|naked|playboy|playmate|penthouse|pin ?up|bikini|babes|hentai|porn/,
    /lingerie|swimsuit|girls|beaut(y|ies)\b(?! of chaos)|amateur|models|fantas(y|ies)|glamour|heaven|lesbian/,
    /men'?s club|exotic|poses|smut|adam (and|&) eve|x-philes|sakura|centerfold|hot pics/
].map((re) => re.source).join("|"), "i");
const COMMERCIAL = /_(19[89]\d)_[A-Za-z]|_(?!(January|February|March|April|May|June|July|August|September|October|November|December|Creek)_)[A-Z][A-Za-z]+_(19[89]\d)$/;
const IMAGES = /\.(iso|cdr|img)$/i;
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
    "November", "December"];

/**
 * cached(file, fetcher)
 *
 * Returns the JSON value cached in file (relative to CACHE), or else fetches it, caches it, and returns it.
 */
async function cached(file, fetcher)
{
    let full = path.join(CACHE, file);
    if (fs.existsSync(full)) return JSON.parse(fs.readFileSync(full, "utf8"));
    let value = await fetcher();
    fs.mkdirSync(path.dirname(full), {recursive: true});
    fs.writeFileSync(full, JSON.stringify(value));
    return value;
}

/**
 * request(url, options)
 *
 * fetch() with a few retries, since archive.org sometimes stalls or refuses a burst of requests.
 */
async function request(url, options = {})
{
    for (let tries = 1; ; tries++) {
        try {
            let response = await fetch(url, {...options, signal: AbortSignal.timeout(60000)});
            if (response.status < 500 && response.status != 429) return response;
            if (response.body) await response.body.cancel();
            throw new Error("status " + response.status);
        } catch (err) {
            if (tries >= 4) throw err;
            await new Promise((resolve) => setTimeout(resolve, 2000 * tries));
        }
    }
}

/**
 * search(query, name)
 *
 * Returns every item that the archive.org scrape API returns for query (cached as search-name.json).
 */
async function search(query, name)
{
    return cached("search-" + name + ".json", async () => {
        let items = [], cursor;
        do {
            let url = "https://archive.org/services/search/v1/scrape?count=10000" +
                "&fields=identifier,title,date,downloads,language&q=" + encodeURIComponent(query) +
                (cursor ? "&cursor=" + encodeURIComponent(cursor) : "");
            let data = await (await request(url)).json();
            items.push(...data.items);
            cursor = data.cursor;
        } while (cursor);
        return items;
    });
}

/**
 * isoFiles(id)
 *
 * Returns the item's ISO images (name and size), from its metadata (cached as files/id.json).
 */
async function isoFiles(id)
{
    let files = await cached(path.join("files", id + ".json"), async () => {
        let data = await (await request("https://archive.org/metadata/" + encodeURIComponent(id) + "/files")).json();
        return (data.result || []).filter((file) => IMAGES.test(file.name)).map((file) => ({
            name: file.name, size: +file.size || 0
        }));
    });
    return files;
}

/**
 * readRange(url, offset, length)
 *
 * Returns a Buffer with the requested bytes of url, or null if the server doesn't return them.
 */
async function readRange(url, offset, length)
{
    let response = await request(url, {headers: {Range: "bytes=" + offset + "-" + (offset + length - 1)}});
    if (response.status != 206) {
        if (response.body) await response.body.cancel();
        return null;
    }
    return Buffer.from(await response.arrayBuffer());
}

/**
 * readPVD(id, file)
 *
 * Reads sector 16 of an ISO file and returns {kind, date} (kind is "iso", "hs", or "" if it's neither, and date
 * is "YYYY-MM", if known), cached in pvd/id/file.json.  The date is the volume's creation (or else modification)
 * date, unless that's January 1st (a common placeholder), in which case it's the newest date of the records in
 * the root directory's first sector (if any).
 */
async function readPVD(id, file)
{
    return cached(path.join("pvd", id, file.replace(/[\/\\]/g, "_") + ".json"), async () => {
        let url = "https://archive.org/download/" + encodeURIComponent(id) + "/" +
            file.split("/").map(encodeURIComponent).join("/");
        let b = await readRange(url, 32768, 2048);
        if (!b) return {kind: ""};
        let kind = "", hs = 0;
        if (b[0] == 1 && b.toString("latin1", 1, 6) == "CD001") {
            kind = "iso";
        } else if (b[8] == 1 && b.toString("latin1", 9, 14) == "CDROM") {
            kind = "hs"; hs = 8;                // High Sierra: an extra 8-byte block number first
        }
        let blkSize = kind? b.readUInt16LE(128 + hs) : 0;
        if (blkSize != 512 && blkSize != 1024 && blkSize != 2048) return {kind: ""};
        let date = "";
        let step = hs ? 16 : 17;            // creation and modification dates (High Sierra's have no time zone)
        for (let off = hs ? 790 : 813; !date && off <= (hs ? 806 : 830); off += step) {
            let m = b.toString("latin1", off, off + 8).match(/^(19[89]\d|20[0-2]\d)(0[1-9]|1[0-2])(\d\d)$/);
            if (m && m[2] + m[3] != "0101") date = m[1] + "-" + m[2];
        }
        if (!date) {
            /**
             * The root directory record is at offset 156 (180 on High Sierra), with its extent's (logical) block
             * number at offset 2 and each record's date (year - 1900, then month) at offset 18.
             */
            let root = b.readUInt32LE(156 + hs * 3 + 2) * blkSize, newest = "";
            let d = root > 32768 && root < 819200000 ? await readRange(url, root, 2048) : null;
            for (let off = 0; d && off + 34 <= d.length && d[off]; off += d[off]) {
                let y = 1900 + d[off + 18], m = d[off + 19];
                if (y >= 1985 && y <= 2001 && m >= 1 && m <= 12) {
                    let s = y + "-" + String(m).padStart(2, "0");
                    if (s > newest) newest = s;
                }
            }
            date = newest;
        }
        return {kind, date};
    });
}

/**
 * parallel(items, n, fn)
 */
async function parallel(items, n, fn)
{
    let next = 0, done = 0;
    let worker = async () => {
        while (next < items.length) {
            let i = next++;
            try {
                await fn(items[i]);
            } catch (err) {
                console.error(items[i].identifier + ": " + err.message);
            }
            if (++done % 250 == 0) console.error(done + " of " + items.length);
        }
    };
    await Promise.all(Array.from({length: n}, worker));
}

const str = (v) => [].concat(v ?? []).join("; ");

/**
 * titleDate(text)
 *
 * Returns "YYYY-MM" if text has a month and year (eg, "Aug 1994", "September 1993", "Sept92", "1996 April",
 * "1994-11", "199309"), or "".
 */
function titleDate(text)
{
    text = text.replace(/_/g, " ");
    let m = text.match(/\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?[ ,-]*'?((?:19)?[89]\d)\b/i);
    if (m) {
        let mon = MONTHS.findIndex((name) => name.slice(0, 3).toLowerCase() == m[1].toLowerCase()) + 1;
        let year = m[2].length == 2 ? "19" + m[2] : m[2];
        return year + "-" + String(mon).padStart(2, "0");
    }
    m = text.match(/\b(19[89]\d)[ ,-]*(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b/i);
    if (m) {
        let mon = MONTHS.findIndex((name) => name.slice(0, 3).toLowerCase() == m[2].toLowerCase()) + 1;
        return m[1] + "-" + String(mon).padStart(2, "0");
    }
    m = text.match(/(?:^|[^\d])(19[89]\d)[ .-]?(0[1-9]|1[0-2])(?:[^\d]|$)/);
    return m ? m[1] + "-" + m[2] : "";
}

/**
 * cleanTitle(title)
 *
 * Removes bracketed tags, parenthesized ones (except those naming a collection, edition, volume, etc), ISBNs, file
 * extensions, and dates from a title, and capitalizes an all-lowercase title.
 */
function cleanTitle(title)
{
    let t = title.replace(/_/g, " ").replace(/\.(iso|bin|img|cdr|zip|7z)\b/gi, "");
    let stripped = t.replace(/\[[^\]]*\]|\(([^)]*)\)/g, (group, inner) =>
        inner && /collection|edition|vol|issue|number|series|#/i.test(inner) && !/\b19[89]\d\b/.test(inner) ?
            " " + inner + " " : " ");
    if (stripped.replace(/[^a-z0-9]/gi, "").length >= 4) t = stripped;
    t = t.replace(/^\s*(ISBN\s*)?[0-9]-[0-9]{4,5}-[0-9]{3,4}-[0-9X]\s*/i, "")
        .replace(/\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?[ ,-]*'?(19)?[89]\d\b/gi, " ")
        .replace(/\b(spring|summer|fall|autumn|winter)\s+(19)?[89]\d\b/gi, "$1 ")
        .replace(/\b19[89]\d[ ,-]*(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b/gi, " ")
        .replace(/[,:;-]*\s*\b(19[89]\d)\b\s*$/g, " ").replace(/\b19[89]\d[ .-]?(0[1-9]|1[0-2])\b/g, " ")
        .replace(/\bCD ROM\b/gi, "CD-ROM").replace(/\s+/g, " ").replace(/^[\s,:;-]+|[\s,:;-]+$/g, "");
    if (t == t.toLowerCase()) t = t.replace(/\b[a-z]/g, (c) => c.toUpperCase());
    return t;
}

async function main()
{
    if (args.regroup) return writeDiscs(readDiscs());
    let bbs = await search("collection:cdbbsarchive", "cdbbsarchive");
    let images = await search("collection:cdromimages", "cdromimages");
    let included = await search("identifier:(" + Object.keys(INCLUDE).join(" OR ") + ")", "include");
    let inBBS = new Set(bbs.map((item) => item.identifier)), seen = new Set(), candidates = [];
    let year = (item) => {
        let y = +str(item.date).slice(0, 4) || +((str(item.title).match(/\b(19[89]\d)\b/) || [])[1] || 0);
        return y;
    };
    for (let item of [...included, ...bbs, ...images]) {
        if (seen.has(item.identifier)) continue;
        seen.add(item.identifier);
        let title = str(item.title), y = year(item), forced = item.identifier in INCLUDE;
        if (!forced) {
            if (EXCLUDE.has(item.identifier)) continue;
            if (y && (y < 1985 || y > 1999)) continue;
            if (!y && !inBBS.has(item.identifier)) continue;
            if (SKIP.test(title) || SKIP.test(item.identifier)) continue;
            if (/[^\x20-\x7e -ÿ‘-”]/.test(title)) continue;
            if (item.language && !/^(en|eng|english)$/i.test(str(item.language).split(";")[0].trim())) continue;
            if (!inBBS.has(item.identifier) && !KEEP.test(title)) continue;
            if (COMMERCIAL.test(item.identifier) && !STRONG.test(title)) continue;
        }
        candidates.push(item);
    }
    console.error(candidates.length + " candidates");
    await parallel(candidates, 12, async (item) => {
        item.isos = (await isoFiles(item.identifier)).filter((f) => f.size && f.size <= 900 * 1024 * 1024);
    });
    candidates = candidates.filter((item) => item.isos && item.isos.length);
    console.error(candidates.length + " candidates with ISO files");
    await parallel(candidates, 12, async (item) => {
        for (let iso of item.isos) iso.pvd = await readPVD(item.identifier, iso.name);
    });

    let discs = [];
    for (let item of candidates) {
        let isos = item.isos.filter((iso) => iso.pvd && iso.pvd.kind)
            .sort((a, b) => a.name.localeCompare(b.name, "en", {numeric: true}));
        if (!isos.length) continue;
        let title = str(item.title);
        let meta = str(item.date).slice(0, 10), y = year(item);
        let iso = isos[0];
        let date = titleDate(title) || titleDate(item.identifier), source = "title";
        if (!date && /^\d{4}-\d\d/.test(meta) && !meta.endsWith("-01-01")) {
            date = meta.slice(0, 7); source = "item";
        }
        if (!date && iso.pvd.date) {
            let py = +iso.pvd.date.slice(0, 4);
            if (y ? (py == y || py == y - 1) : py <= 1999) {
                date = iso.pvd.date; source = "volume";
            }
        }
        if (!date || (+date.slice(0, 4) < 1985 || +date.slice(0, 4) > 1999) && !(item.identifier in INCLUDE)) continue;
        let name = NAMES[item.identifier] || INCLUDE[item.identifier] || cleanTitle(title);
        if (isos.length > 1) name += " Disc 1";
        discs.push({
            id: item.identifier, file: iso.name, size: iso.size, name, date, source, downloads: item.downloads || 0,
            forced: item.identifier in INCLUDE
        });
    }
    discs.sort((a, b) => (b.forced - a.forced) || (b.downloads - a.downloads));
    /**
     * Some discs were uploaded more than once, so we skip a disc with the same (simplified) name and date as one
     * already listed, or an image of the same size.
     */
    let keys = new Set(), list = [];
    for (let disc of discs) {
        let key = disc.name.toUpperCase().replace(/\b(THE|AND|DISC 1|CD-?ROM|CD)\b|[^A-Z0-9]/g, "") + disc.date;
        if (keys.has(key) || keys.has(disc.size)) continue;
        keys.add(key).add(disc.size);
        if (list.length < MAX) list.push(disc);
    }
    /**
     * Each entry is [path, name, disc].
     */
    let entries = list.map((disc) => {
        let [y, m] = disc.date.split("-");
        return ["ia:" + disc.id + "/" + disc.file.split("/").map(encodeURIComponent).join("/"),
            disc.name + " (" + MONTHS[+m - 1] + " " + y + ")", disc];
    });
    if (args.list) {
        for (let [, name, disc] of entries.sort((a, b) => compare(a[1], b[1]))) {
            let info = String(disc.downloads).padStart(7) + " " + disc.source.padEnd(6) + " " + disc.id;
            console.log(info + " | " + name);
        }
        return;
    }
    writeDiscs(entries);
}

/**
 * compare(a, b)
 *
 * Compares names with uppercase ASCII comparisons.
 */
function compare(a, b)
{
    a = a.toUpperCase();
    b = b.toUpperCase();
    return a < b ? -1 : a > b ? 1 : 0;
}

/**
 * writeData(file, data)
 */
function writeData(file, data)
{
    fs.mkdirSync(path.dirname(file), {recursive: true});
    fs.writeFileSync(file, JSON.stringify(data, null, 2) + "\n");
}

/**
 * writeDiscs(entries)
 *
 * Writes discs.json, discs/pcjs.json, discs/internet-archive.json, and its lists (one per category, each sorted
 * by name) of the Internet Archive discs in entries (each [path, name]).
 */
function writeDiscs(entries)
{
    let lists = new Map(), menus = {};
    for (let [title, file] of CATEGORIES) {
        if (file) {
            lists.set(file, {});
            menus[title] = "internet-archive/" + file;
        } else {
            for (let [title, file] of SHAREWARE) {
                lists.set(file, {});
                menus[title] = "internet-archive/" + file;
            }
        }
    }
    let matchers = CATEGORIES.filter(([, file]) => file).sort((a, b) => a[2] - b[2]);
    for (let [p, name] of entries.sort((a, b) => compare(a[1], b[1]))) {
        let match = matchers.find(([, , , re]) => re.test(name));
        let file = match ? match[1] : SHAREWARE.find(([, , year]) => +name.match(/(\d{4})\)$/)[1] <= year)[1];
        lists.get(file)[p] = name;
    }
    fs.rmSync(IA_DIR, {recursive: true, force: true});
    for (let [file, list] of lists) writeData(path.join(IA_DIR, file), list);
    writeData(path.join(DISCS_DIR, "internet-archive.json"), {"@menus": menus});
    writeData(path.join(DISCS_DIR, "pcjs.json"), PCJS);
    writeData(DISCS, {"@menus": {
        "PCjs": "discs/pcjs.json",
        "Internet Archive": {"@menu": "discs/internet-archive.json", "@prefix": "ia:"}
    }});
    console.error("wrote " + entries.length + " discs to " + path.relative(ROOT, IA_DIR));
}

/**
 * readDiscs()
 *
 * Returns the Internet Archive discs in the lists, as [path, name] entries.
 */
function readDiscs()
{
    let entries = [];
    let menus = JSON.parse(fs.readFileSync(path.join(DISCS_DIR, "internet-archive.json"), "utf8"))["@menus"];
    for (let title in menus) {
        let list = JSON.parse(fs.readFileSync(path.join(DISCS_DIR, menus[title]), "utf8"));
        entries.push(...Object.entries(list));
    }
    return entries;
}

await main();
