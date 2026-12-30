---
layout: default
heading: Welcome to BASIC-DOS
permalink: /
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb.json
    autoMount:
      A: "BASIC-DOS Home Page Demo"
---

# PC DOS Reimagined

Read the [Blog](blog/), check out the [Preview](machines/demos/preview/), see a few of the original [Demos](machines/demos/), and then download the current [Release](#release).

{% include machine.html id="ibm5150" %}

[![BASIC-DOS 1.00](assets/images/BASIC-DOS-Cover.gif)](machines/demos/preview/)

## Release

The current [BASIC-DOS Release Diskettes](disks/release/) are two 360K diskettes (or one 1.44M diskette): Disk 1 boots BASIC-DOS, with its system files and most of its assembly language utilities, and Disk 2 has the rest (SERVER, SM, and VI), the utilities written in BASIC, the demo programs, and the PC DOS 1.00 BASIC samples.

When we say that BASIC-DOS comes with a "basic" set of utilities, we mean that both figuratively and literally, because while some are written in assembly language, many are in fact written in BASIC, including [CHKDSK](docs/bdman/cmd/external/chkdsk/), [FORMAT](docs/bdman/cmd/external/format/), [MODE](docs/bdman/cmd/external/mode/), and more.  BASIC-DOS takes its commitment to BASIC integration, performance, and ease-of-use very seriously.

For more information about the project status, click [here](STATUS.md).

## Build

Everything needed to build BASIC-DOS is in this repository, including the PC emulator (`tools/pc/pc.js`), the MS-DOS 3.20 disk image that the build runs on, and the original Microsoft tools (in `src/tools`).  You provide [Node.js](https://nodejs.org/), a Bash shell, and for the web site, [Ruby](https://www.ruby-lang.org/) and [Bundler](https://bundler.io/).  If [Bun](https://bun.sh/) is installed, too, the build scripts run `pc.js` with it instead of Node.js, which makes builds faster.

1. Clone the repository and install its Node.js packages:

       git clone https://github.com/jeffpar/basicdos
       cd basicdos
       npm install

   Keep the folder's name (`basicdos`), since `pc.js` uses it to find the BASIC-DOS system files.

2. Build BASIC-DOS:

       ./mkdos.sh

   This starts MS-DOS 3.20 in your terminal, on an emulated COMPAQ DeskPro 386 whose drive D: is the `src` folder, builds DEBUG binaries and then FINAL (release) binaries, and quits when it's done.  To build only one, use `./mkdos.sh debug` or `./mkdos.sh final`, and add `clean` to rebuild everything.  If a build fails, it stops at a DOS prompt: press CTRL-D and type `abort` to leave without saving anything.

3. Boot what you just built, in your terminal, on an emulated IBM PC AT (type `QUIT` to exit):

       ./boot.sh

   Other configurations include `./boot.sh fpu` (with an 80287), `./boot.sh hd` (from a hard disk), and `./boot.sh 86box` (in [86Box](https://86box.net/) instead of `pc.js`); see the comments in `boot.sh` for details.  To run the regression tests instead, use `tools/tests/quick.sh`.

4. To put your build on the disks that the web site's demos use, set up the [PCjs](https://github.com/jeffpar/pcjs) repository, too (for its `diskimage.js` utility), and set `PCJS` to its location:

       git clone https://github.com/jeffpar/pcjs ../pcjs
       export PCJS="$(cd ../pcjs && pwd)"
       (cd "$PCJS" && npm install)

   Some of the disks also have files from two other disks (the PC DOS 1.00 BASIC samples, and Wolfenstein 3D), so extract those once:

       node "$PCJS/tools/diskimage/diskimage.js" https://diskettes.pcjs.org/pcx86/sys/dos/ibm/1.00/PCDOS100.json --extract --dest=tools/pc/disks/PCDOS100
       node "$PCJS/tools/diskimage/diskimage.js" https://harddisks.pcjs.org/pcx86/10mb/COMPAQ331-WOLF3D.json --extract --dest=tools/pc/disks/COMPAQ331-WOLF3D

   Then update the disks:

       npx gulp demos

   While `PCJS` is set, `mkdos.sh` also does this after every successful build: FINAL builds update `disks/current`, and DEBUG builds update `disks/debug`.  Without this step, the demos use the disk images that came with the repository.

5. Start your own copy of the web site with [Jekyll](https://jekyllrb.com/), and open [http://localhost:4040](http://localhost:4040):

       bundle install
       bundle exec jekyll serve --config _config.yml,_developer.yml

   Add `?debug=true` to a demo page's URL (eg, `http://localhost:4040/machines/demos/?debug=true`) to use the DEBUG disks in `disks/debug`, if you've built them, and `?speaker=false` to silence its PC speaker.  If you open the repository in VS Code, its tasks start this server and `gulp watch` for you.

Once `mkdos.sh` has built BASIC-DOS, `mk.sh` can build it again on BASIC-DOS itself.  For more about both builds, see the [src](https://github.com/jeffpar/basicdos/blob/main/src/README.md) folder.

## Networking

BASIC-DOS has built-in support for TCP/IP and network drives, so a machine on your own copy of the web site (see step 5 of [Build](#build)) can use a folder on your computer as a drive:

1. In the repository's folder, start the network gateway, with the folder to share in place of `<folder>`:

       node tools/net/gateway.js --ws=5151 --share=MAC=$HOME/<folder>

   `MAC` is the name of the share, and can be any short name without blanks.  Leave the gateway running while you use the drive, and press CTRL-C to stop it.

2. Open the [Networking](machines/demos/bd/net/at/) demo from your local web site, with the gateway's address at the end of the URL (and reload the page if it was already open):

       http://localhost:4040/machines/demos/bd/net/at/#gateway=ws://localhost:5151

3. At the BASIC-DOS prompt, connect drive E: to the share:

       NET USE E: \\BASICDOS.COM\MAC
       DIR E:

   The network drive is E: on this machine, but it can have another letter on others (eg, C: on the [IBM PC](machines/demos/bd/net/pc/) demo); `NET USE` by itself displays it.

The drive is the folder itself, not a copy, so anything that BASIC-DOS saves, changes, or deletes there changes on your computer, too.  Only files with valid DOS names (up to 8 characters, plus an extension of up to 3) are visible.  The gateway accepts connections only from your own computer, and only from its local web pages.

For more about network drives, including how to use them with `pc.js`, see [NET](docs/bdman/cmd/external/net/).

## Structure

The operating system is in `src`, the emulated machines that run it are in `machines`, and most of the other folders are for the web site or the build.  Nearly every folder in `src` has a README of its own.

| Folder | Contents |
|--------|----------|
| [src/os](https://github.com/jeffpar/basicdos/tree/main/src/os) | BASIC-DOS itself: the boot sector (`boot`), built-in drivers (`dev`), kernel (`dos`, and `dos32` for an 80386), COMMAND.COM and the BASIC compiler (`cmd`), loadable drivers (`dd`), utilities (`util`), libraries (`dll`), session manager (`sm`), and the include files they share (`inc`) |
| [src/demos](https://github.com/jeffpar/basicdos/tree/main/src/demos) | The demo programs, such as ATAXX and BROGUE |
| [src/tests](https://github.com/jeffpar/basicdos/tree/main/src/tests) | The regression tests, and other test programs |
| [src/configs](https://github.com/jeffpar/basicdos/tree/main/src/configs) | The configurations that `boot.sh` and `quick.sh` boot |
| [src/tools](https://github.com/jeffpar/basicdos/tree/main/src/tools) | The assemblers, compilers, linkers, and other tools that run inside the emulator during a build |
| [src/msbasic](https://github.com/jeffpar/basicdos/tree/main/src/msbasic) | Microsoft's GW-BASIC, for comparison and testing only |
| [tools](https://github.com/jeffpar/basicdos/tree/main/tools) | The tools that run on your own computer: the `pc.js` emulator (`pc`), test scripts (`tests`), and the network and Claude gateways (`net` and `claude`) |
| [disks](https://github.com/jeffpar/basicdos/tree/main/disks) | Disk images: the ones the web site uses (`current`), the [release diskettes](disks/release/) page (`release`), and the MS-DOS and OS/2 disks (`historical`); `disks.json` defines what's on each BASIC-DOS disk |
| [docs](docs/) | The [BASIC-DOS Manual](docs/bdman/) (`bdman`) and [Technical Reference](docs/bdtech/) (`bdtech`) |
| [machines](https://github.com/jeffpar/basicdos/tree/main/machines) | The PCjs emulator's sources and machine configurations (`pcx86`, `dec`, and `modules`), and the [demo](machines/demos/) pages that use them (`demos`) |
| [blog](blog/) | The blog |
| `_includes`, `_layouts`, `_sass`, [assets](https://github.com/jeffpar/basicdos/tree/main/assets) | The web site's templates, styles, scripts, fonts, and images |

These files are in the root folder:

| File | Purpose |
|------|---------|
| `mkdos.sh`, `mk.sh` | Build BASIC-DOS, on MS-DOS 3.20 or on BASIC-DOS itself |
| `boot.sh` | Boots the latest build in your terminal |
| `gulpfile.js` | Builds the disk images (`npx gulp demos`, or `npx gulp watch` to update them whenever a file changes) |
| `manifest.txt` | Lists the files that go on the BASIC-DOS disks |
| `package.json` | Lists the Node.js packages, and its `version` is also the BASIC-DOS version |
| `_config.yml`, `_developer.yml` | Configure Jekyll, for the public web site and for a local one |
| [STATUS.md](STATUS.md) | The project's status: what's been completed, and what remains |

## License

[BASIC-DOS](https://github.com/jeffpar/basicdos) is an open-source project on [GitHub](https://github.com/jeffpar) released under the terms of an [MIT License](/LICENSE.txt).
