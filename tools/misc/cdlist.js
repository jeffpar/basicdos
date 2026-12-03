#!/usr/bin/env node
/**
 * Builds the lists of CD-ROM images that the CD-ROM machines offer: machines/pcx86/discs.json, whose menus (see
 * DiskMenu in machines/pcx86/modules/v2/diskmenu.js) are "PCjs" (discs/pcjs.json, the discs that PCjs hosts) and
 * "Internet Archive" (discs/internet-archive.json, whose menus are the lists in discs/internet-archive, one per
 * category in CATEGORIES); _includes/machine.html gives every ATAPI drive discs.json as its "discs" setting.
 *
 * Usage: node tools/misc/cdlist.js [--cache=folder] [--max=n] [--list] [--rebuild] [--regroup]
 *        node tools/misc/cdlist.js --include=url [--name=name] [--date=YYYY-MM] [--group=title] [--cache=folder]
 *
 * Candidates come from archive.org's Shareware CD-ROMs collection (cdbbsarchive) and the CD-ROM Images collection
 * (cdromimages) items dated before 1992 or whose titles look like shareware, developer, or magazine discs (see
 * KEEP), published from 1985 through 1999.  A candidate is listed only if:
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
 * The lists are the record of what's listed: a run adds the candidates that aren't listed (one disc per item, and
 * one per name and date or image size; an item with several images gets its first, as "name (Disc n)") to the
 * discs the lists already have (with their names, whether a run or --include chose them or they were added by
 * hand), except those of items now in EXCLUDE, and keeps the oldest --max of them (default 1000; within a month,
 * listed discs first, then the most-downloaded).  --rebuild starts over instead, listing only the candidates, so
 * it drops every disc they don't include (eg, after a change to SKIP or the date rules); --include any you want
 * to keep afterward.  Each disc is named "name (Month Year)", and the lists are sorted by name, each disc in the
 * list that listFor chooses.  Each Internet Archive path is written as "ia:identifier/file.iso"; the HDC
 * replaces "ia:" with the CORS proxy's archive.org download prefix (see tools/cdproxy), which it gets from the
 * disc list's "Remote Disc" option.
 *
 * Search results, item metadata, and volume descriptors are cached in the --cache folder (default
 * tools/pc/disks/tmp-cdlist), so a rerun only fetches what's missing; delete the folder to start over.
 * --list prints the discs a run would add (or, with --rebuild, list), with their download counts and date
 * sources, instead of writing the lists.
 *
 * --regroup rewrites the lists with the discs they already have (without fetching anything), after a change to
 * CATEGORIES or SHAREWARE.
 *
 * --include adds one disc to the lists (replacing the image's entry, if it's listed) and rewrites them as
 * --regroup does.  The url is an archive.org item's details page (eg, https://archive.org/details/SuperBlue),
 * which selects the item's first usable image, or a download URL that names the image, or just the item's
 * identifier.  The image must pass the same checks as above, and the disc gets its name (see discName) and date
 * the same way, unless --name or --date (eg, 1989-10) is given; it's listed in the category its name matches,
 * unless --group names a list (eg, --group="Early CD-ROMs"), which is recorded in GROUPS_FILE so every run lists
 * the item's discs there (--group="" removes the item's entry).
 */

import fs from "fs";
import path from "path";
import { fileURLToPath } from "url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const DISCS = path.join(ROOT, "machines/pcx86/discs.json");
const DISCS_DIR = path.join(ROOT, "machines/pcx86/discs");
const IA_DIR = path.join(DISCS_DIR, "internet-archive");
const GROUPS_FILE = path.join(ROOT, "tools/misc/cdgroups.json");
/**
 * Each option is "--name=value" or "--name value" (the next argument, unless it's another option), or "--name"
 * alone (true).
 */
const args = {};
for (let i = 2, argv = process.argv; i < argv.length; i++) {
    let m = argv[i].match(/^--([^=]+)(?:=(.*))?$/);
    if (!m) throw new Error("unexpected argument: " + argv[i]);
    args[m[1]] = m[2] ?? (i + 1 < argv.length && !argv[i + 1].startsWith("--") ? argv[++i] : true);
}
const CACHE = path.resolve(args.cache || path.join(ROOT, "tools/pc/disks/tmp-cdlist"));
const MAX = +(args.max || 1000);

/**
 * The lists chosen with --group, as {identifier: title}, which override the lists that names select.
 */
const GROUPS = fs.existsSync(GROUPS_FILE) ? JSON.parse(fs.readFileSync(GROUPS_FILE, "utf8")) : {};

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
 * The "Early CD-ROMs" list comes first in rank as well, so every disc from before 1990 is listed there.
 */
const CATEGORIES = [
    ["Early CD-ROMs", "early.json", 0, /\b198\d\)$/],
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
    ["Shareware Collections (1990-1993)", "shareware-1993.json", 1993],
    ["Shareware Collections (1994-1995)", "shareware-1995.json", 1995],
    ["Shareware Collections (1996-1997)", "shareware-1997.json", 9999]
];

/**
 * Items that are never listed (eg, duplicates that the name check misses, or discs that are mostly unusable);
 * a run removes any that the lists have.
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
    /win(95|98|nt|2k|xp) (install|setup|cd)|ms-?dos \d|pc-?dos \d|os[\/ ]?2 warp \d|millennium developer|recovery/,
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

/**
 * itemYear(item)
 *
 * Returns the item's year, from its date or else its title, or 0 if neither has one.
 */
function itemYear(item)
{
    return +str(item.date).slice(0, 4) || +((str(item.title).match(/\b(19[89]\d)\b/) || [])[1] || 0);
}

/**
 * discDate(item, iso)
 *
 * Returns {date, source} for the item's disc image iso (date is "YYYY-MM", or "" if it isn't known): the date in
 * the item's title or identifier, else the item's date unless it's January 1st, else the volume's date if that's
 * in the item's year (or the year before).  A volume date more than two years after the title's or item's date
 * replaces it, since that date is then the software's (eg, an ISO made from Windows 1.0 floppies, or a later
 * release of the disc), not the disc's.
 */
function discDate(item, iso)
{
    let meta = str(item.date).slice(0, 10), y = itemYear(item);
    let date = titleDate(str(item.title)) || titleDate(item.identifier), source = "title";
    if (!date && /^\d{4}-\d\d/.test(meta) && !meta.endsWith("-01-01")) {
        date = meta.slice(0, 7); source = "item";
    }
    let py = +(iso.pvd.date || "0").slice(0, 4);
    if (date ? py > +date.slice(0, 4) + 2 : py && (y ? py == y || py == y - 1 : py <= 1999)) {
        date = iso.pvd.date; source = "volume";
    }
    return {date, source};
}

/**
 * discName(name, all, iso)
 *
 * Returns name with " (Disc n)" at the end if it ends with "Disc n" (or "- Disc n"), or if the item has several
 * images (all, sorted), n from the image iso's name (eg, "Disc 2.iso") or else its place in the item.
 */
function discName(name, all, iso)
{
    let m = name.match(/\s*-?\s+Disc (\d+)$/i);
    if (m) return name.slice(0, m.index) + " (Disc " + m[1] + ")";
    if (all.length < 2) return name;
    m = iso.name.match(/\bdis[ck]\s*(\d+)/i);
    return name + " (Disc " + (m ? +m[1] : all.indexOf(iso) + 1) + ")";
}

/**
 * discPath(id, file)
 *
 * Returns the list path ("ia:identifier/file", with the file's path encoded) of an item's image.
 */
function discPath(id, file)
{
    return "ia:" + id + "/" + file.split("/").map(encodeURIComponent).join("/");
}

/**
 * includeDisc(url)
 *
 * Adds the disc that url (an archive.org details or download URL, or an item identifier) selects to the lists.
 */
async function includeDisc(url)
{
    let m = String(url)
        .match(/^(?:https?:\/\/(?:www\.)?archive\.org\/(?:details|download)\/)?([^\/?#]+)(?:\/([^?#]+))?/);
    if (!m) throw new Error("not an archive.org item URL: " + url);
    let id = decodeURIComponent(m[1]), want = m[2] ? decodeURIComponent(m[2]) : "";
    let item = await cached(path.join("meta", id + ".json"), async () => {
        let api = "https://archive.org/metadata/" + encodeURIComponent(id) + "/metadata";
        let data = await (await request(api)).json();
        if (!data.result) throw new Error("unable to find item " + id);
        return data.result;
    });
    item.identifier = id;
    let all = (await isoFiles(id)).sort((a, b) => a.name.localeCompare(b.name, "en", {numeric: true}));
    let isos = all.filter((f) => !want || f.name == want);
    let iso, problem = want ? "no image named " + want : "no .iso, .cdr, or .img image";
    for (let f of isos) {
        if (!f.size || f.size > 900 * 1024 * 1024) {
            problem = f.name + " is larger than 900Mb";
            continue;
        }
        f.pvd = await readPVD(id, f.name);
        if (f.pvd.kind) {
            iso = f;
            break;
        }
        problem = f.name + " isn't an ISO 9660 or High Sierra image with 2K (or smaller) blocks";
    }
    if (!iso) throw new Error(id + ": " + problem);
    let {date, source} = args.date ? {date: args.date, source: "--date"} : discDate(item, iso);
    if (!/^(19|20)\d\d-(0[1-9]|1[0-2])$/.test(date)) {
        throw new Error(id + ": " + (date ? "invalid date " + date : "date unknown (use --date=YYYY-MM)"));
    }
    if (args.group !== undefined) {
        if (args.group === "") {
            delete GROUPS[id];
        } else if (!lists().some(([title]) => title == args.group)) {
            throw new Error("unknown group \"" + args.group + "\"; use one of:\n" +
                lists().map(([title]) => "  \"" + title + "\"").join("\n"));
        } else {
            GROUPS[id] = args.group;
        }
    }
    let name = args.name || discName(NAMES[id] || cleanTitle(str(item.title)), all, iso);
    let [y, mon] = date.split("-");
    name += " (" + MONTHS[+mon - 1] + " " + y + ")";
    let discP = discPath(id, iso.name);
    let entries = readDiscs().filter(([p, old]) => {
        if (p != discP) return true;
        console.error("replacing " + old);
        return false;
    });
    entries.push([discP, name]);
    writeDiscs(entries);
    if (args.group !== undefined) {
        writeData(GROUPS_FILE, Object.fromEntries(Object.entries(GROUPS).sort(([a], [b]) => compare(a, b))));
    }
    console.error("listed " + name + " (date from " + source + ") in " + listFor(name, id)[0]);
}

async function main()
{
    if (args.group !== undefined && !args.include) {
        console.error("--group needs --include");
        process.exit(1);
    }
    if (args.include) {
        try {
            return await includeDisc(args.include);
        } catch (err) {
            console.error(err.message);
            process.exit(1);
        }
    }
    if (args.regroup) return writeDiscs(readDiscs());
    /**
     * The discs already listed (unless --rebuild), as {identifier, file, path, name}, minus EXCLUDE's.
     */
    let listed = args.rebuild ? [] : readDiscs().map(([p, name]) => {
        let i = p.indexOf("/");
        return {identifier: p.slice(3, i), file: decodeURIComponent(p.slice(i + 1)), path: p, name};
    }).filter((disc) => {
        if (!EXCLUDE.has(disc.identifier)) return true;
        console.error("removing " + disc.name);
        return false;
    });
    let bbs = await search("collection:cdbbsarchive", "cdbbsarchive");
    let images = await search("collection:cdromimages", "cdromimages");
    let inBBS = new Set(bbs.map((item) => item.identifier)), candidates = [];
    let seen = new Set(listed.map((disc) => disc.identifier));
    for (let item of [...bbs, ...images]) {
        if (seen.has(item.identifier)) continue;
        seen.add(item.identifier);
        let title = str(item.title), y = itemYear(item);
        if (EXCLUDE.has(item.identifier)) continue;
        if (y && (y < 1985 || y > 1999)) continue;
        if (!y && !inBBS.has(item.identifier)) continue;
        if (SKIP.test(title) || SKIP.test(item.identifier)) continue;
        if (/[^\x20-\x7e -ÿ‘-”]/.test(title)) continue;
        if (item.language && !/^(en|eng|english)$/i.test(str(item.language).split(";")[0].trim())) continue;
        if (!inBBS.has(item.identifier) && !(y && y < 1992) && !KEEP.test(title)) continue;
        if (COMMERCIAL.test(item.identifier) && !STRONG.test(title)) continue;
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
        let iso = isos[0];
        let {date, source} = discDate(item, iso);
        if (!date || +date.slice(0, 4) < 1985 || +date.slice(0, 4) > 1999) continue;
        let all = item.isos.sort((a, b) => a.name.localeCompare(b.name, "en", {numeric: true}));
        let name = discName(NAMES[item.identifier] || cleanTitle(str(item.title)), all, iso);
        discs.push({
            id: item.identifier, file: iso.name, size: iso.size, name, date, source, downloads: item.downloads || 0
        });
    }
    discs.sort((a, b) => a.date.localeCompare(b.date) || b.downloads - a.downloads);
    /**
     * Some discs were uploaded more than once, so we skip a disc with the same (simplified) name and date as one
     * already listed, or an image of the same size (the listed discs' sizes come from their items' metadata).
     */
    let key = (name, date) => name.toUpperCase().replace(/\b(THE|AND|DISC 1|CD-?ROM|CD)\b|[^A-Z0-9]/g, "") + date;
    let keys = new Set(), list = [];
    await parallel(listed, 12, async (disc) => {
        let iso = (await isoFiles(disc.identifier)).find((f) => f.name == disc.file);
        if (iso && iso.size) keys.add(iso.size);
    });
    for (let disc of listed) {
        let m = disc.name.match(/^(.*) \((\w+) (\d{4})\)$/);
        if (m) keys.add(key(m[1], m[3] + "-" + String(MONTHS.indexOf(m[2]) + 1).padStart(2, "0")));
    }
    for (let disc of discs) {
        let k = key(disc.name, disc.date);
        if (keys.has(k) || keys.has(disc.size)) continue;
        keys.add(k).add(disc.size);
        list.push(disc);
    }
    /**
     * Keep the oldest MAX of the listed and new discs (a listed disc's date comes from its name).
     */
    let dated = [...listed.map((disc) => {
        let m = disc.name.match(/\((\w+) (\d{4})\)$/);
        return {disc, date: m ? m[2] + "-" + String(MONTHS.indexOf(m[1]) + 1).padStart(2, "0") : "", listed: 1};
    }), ...list.map((disc) => ({disc, date: disc.date, listed: 0}))];
    dated.sort((a, b) => a.date.localeCompare(b.date) || b.listed - a.listed || b.disc.downloads - a.disc.downloads);
    let kept = new Set(dated.slice(0, MAX).map((d) => d.disc));
    for (let disc of listed) if (!kept.has(disc)) console.error("removing " + disc.name);
    let removed = listed.length;
    listed = listed.filter((disc) => kept.has(disc));
    removed -= listed.length;
    list = list.filter((disc) => kept.has(disc));
    console.error(listed.length + " discs kept, " + removed + " removed, " + list.length + " added");
    /**
     * Each entry is [path, name, disc].
     */
    let entries = list.map((disc) => {
        let [y, m] = disc.date.split("-");
        return [discPath(disc.id, disc.file), disc.name + " (" + MONTHS[+m - 1] + " " + y + ")", disc];
    });
    if (args.list) {
        for (let [, name, disc] of entries.sort((a, b) => compare(a[1], b[1]))) {
            let info = String(disc.downloads).padStart(7) + " " + disc.source.padEnd(6) + " " + disc.id;
            console.log(info + " | " + name);
        }
        return;
    }
    writeDiscs([...listed.map((disc) => [disc.path, disc.name]), ...entries]);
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
    for (let [p, name] of entries.sort((a, b) => compare(a[1], b[1]))) {
        lists.get(listFor(name, p.slice(3, p.indexOf("/")))[1])[p] = name;
    }
    fs.rmSync(IA_DIR, {recursive: true, force: true});
    for (let [file, list] of lists) writeData(path.join(IA_DIR, file), list);
    writeData(path.join(DISCS_DIR, "internet-archive.json"), {"@menus": menus});
    writeData(path.join(DISCS_DIR, "pcjs.json"), PCJS);
    writeData(DISCS, {
        "@files": "/disks/indexes/cdrom-files.json",    // see tools/misc/diskindex.js
        "@menus": {
            "PCjs": "discs/pcjs.json",
            "Internet Archive": {"@menu": "discs/internet-archive.json", "@prefix": "ia:"}
        }
    });
    console.error("wrote " + entries.length + " discs to " + path.relative(ROOT, IA_DIR));
}

/**
 * lists()
 *
 * Returns the [title, file] of every Internet Archive list (the CATEGORIES with files, and the SHAREWARE lists).
 */
function lists()
{
    return [...CATEGORIES.filter(([, file]) => file), ...SHAREWARE];
}

/**
 * listFor(name, id)
 *
 * Returns the [title, file] of the list for item id's disc named name: the list GROUPS chooses for the item, else
 * the lowest-ranked category whose pattern matches the name, or else the SHAREWARE list for its year.
 */
function listFor(name, id)
{
    let group = GROUPS[id] && lists().find(([title]) => title == GROUPS[id]);
    if (GROUPS[id] && !group) console.error("unknown group " + GROUPS[id] + " for " + id + " in " + GROUPS_FILE);
    let match = group || CATEGORIES.filter(([, file]) => file).sort((a, b) => a[2] - b[2])
        .find(([, , , re]) => re.test(name));
    return match || SHAREWARE.find(([, , year]) => +name.match(/(\d{4})\)$/)[1] <= year);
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
