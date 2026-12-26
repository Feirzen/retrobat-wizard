# What changed

Newest first. Written for players: what you will notice.

## 3.6.4 (Dev only, 2026-12-26) - PLAY gets you in faster

- PLAY no longer spends 15 to 20 seconds "getting your games ready" when nothing about your games changed. A Steam update used to set it off every time.
- Pressing PLAY right after opening the wizard skips the second health check.

## 3.6.3 (Dev only, 2026-12-25) - Steam games keep their real names

- A Steam game whose name Steam forgot to fill in (it showed as "appid_204360") now gets its real name back, with its own art and stats: that one is Castle Crashers.

## 3.6.2 (Dev only, 2026-12-25) - opens faster after playing, and a player count check

- The wizard opens faster after a play session, by up to half a minute. It uses the game names it already has and freshens them in the background.
- New button: Check Player Counts. It lists every game with no checked player count, any counts about to change, and the whole 5+ Players shelf. It only looks.
- Left minimised, the controller highlight stops moving, and the wizard keeps a small note of how many window objects it holds, to track down the "used all of its handles" error.

## 3.6.1 (Dev only, 2026-12-21) - both sticks for the mouse, and windows that behave

- The couch mouse switches with BOTH sticks pushed in together, in every game and in the wizard. One stick alone never does it.
- With Ruby's Doghouse open, the wizard leaves the mouse to it and hides its own mouse hint.
- The loading picture, the updater and boxes that open on their own come up in front, then let other windows go over them. Each has a taskbar button to minimise it.
- A wizard that is still open comes back to the front when you close RetroBat.
- Collections can say "players = 5": every game that many people can play, kept up to date by itself.

## 3.6.0 (not released yet) - ready for a private repo

Nothing you will notice. Setups with a friends key now send it along when they
download from the wizard's own GitHub repo (updates, the online library list and
pictures, library games, the Setup Pack, and new installs), and only there. If
GitHub turns the key down, the download is tried the old way. This lets the repo
go private later without breaking anyone's updates.

## 3.5.1 (2026-12-07) - Steven's whole setup, and Browser Games series

**A new setup looks like Steven's**
- The first setup downloads the Setup Pack: pictures (box art, logos, screenshots, fanart) and info (names, descriptions, player counts, genres, series) for every game in Steven's setup, the Browser Games collection look, his console intro videos and his RetroBat start-up videos. No game files are in it.
- Any game of his you add later gets its pictures and info the next time you press PLAY, by itself. Each game gets them once, so anything you change afterwards stays changed.
- His family filter lists, player counts, game series, logo settings and browser-game shelves come with a new setup once, and are never synced again.
- The Browser Games collection is made for you, and the Flash and Windows shelves are tucked into it like on his setup.
- "Get The Setup Pack" in Buttons gets anything new in the pack.

**Browser Games**
- A series of games (several versions of one game) shows as one entry with a stacked logo; press A and pick which one to play. The other versions no longer show up on their own in All Games.
- Logo backgrounds and logo sizes: logos have their solid backgrounds cut away and are trimmed to sit centred.

**Smaller things**
- The wizard window always fits your screen (it was too tall on some screens).
- PLAY button updates.

## 3.4.0 (2026-12-04) - saves you can trust, and a proper start

**Your saves**
- More of every save is kept: Wii and Wii U saves that keep pictures inside them, the Wii's SD card, arcade machine memory and high scores (MAME, Sega Model 3), the Xbox hard drive and PS2 memory cards, Sonic 3 A.I.R. and the Atari Jaguar.
- Saves are backed up every 15 minutes while you play, not only when you quit, so a crash or a power cut loses at most 15 minutes.
- A save is only kept if it held still while it was copied, and putting one back never leaves a half-written file.
- Restore and Export / Import saves bring back the PC ports' saves too, to the right folder under the right name, and refuse while a game is running.

**Starting RetroBat**
- PLAY says Loading... and the wizard waits until the start video is on screen.
- The start video plays while RetroBat loads behind it, then shows Ready: press A to go in. No more RetroBat flashing in front, and its music fades in instead of blasting.
- More start videos and console loading videos, all levelled to the same volume (the health check now checks the loading videos too).
- The PS3 firmware downloads by itself from Sony when you set up PS3.

**Online play**
- A new Online page: games in dropdown lists with their logos, tags for games with their own online, Parsec found or installed for you, help for when a friend can't connect, and a page saying what needs console files (Wii U).
- Admins: messages with replies and thumbs up, a message bell, profiles with pictures, and a clear blocked page.

**Smaller things**
- Logo outlines: a click picks one letter, Shift+click the whole word.
- Check for orphaned games finds games in your folders that RetroBat isn't showing, and you can mark ones that are fine.
- The wizard sleeps while RetroBat is open, says "RetroBat is open", and has its own taskbar icon. Settings that are safe to change while RetroBat runs stay unlocked.
- Pop-ups stay with the wizard instead of on top of everything, and big windows always fit the screen.
- Updates are tougher: a power cut in the middle of one is put back by itself, and a damaged download is fetched again.

## 3.3.1 (2026-11-04) - box art is your choice

- Box art for games with none is now off until you tick it on the Features page. RetroBat's own scraper (START, Scraper) is still the way to get box art, videos and descriptions; the tick box is there for whoever would rather not.

## 3.3.0 (2026-11-04) - ready for friends

**Fixed**
- Family-friendly really hides games now. It switched off the wrong RetroBat setting, so RetroBat kept showing every hidden game. Turn it on and press PLAY.
- Your three favourite games come back when you log in on another computer, and are no longer wiped online when the wizard closes. A favourite that computer does not have is still kept.
- Play-together invites arrive. Every invite, and every Join or No answer, was being thrown away by the other wizard because of how its time was written. A friend still on 3.2 can invite you too.
- Every setup signs in to ScreenScraper with the shared login by itself the next time it presses PLAY, not only brand-new ones. A setup that already has a login keeps its own.
- The online library shows in a couple of seconds. It used to wait for every box art picture to download first, one at a time (about a minute every week, and longer on a new setup); now the list comes straight away and the pictures fill in behind it, eight at a time.

**New**
- Play time follows you. Your time on every game is kept online, so most played and recently played on your profile count every computer you play on, including games that computer does not have.
- Box art for games with none: a game with no pictures at all gets its box art by itself, from the free libretro thumbnails, in time for the next PLAY. Games that already have any picture are never touched, and RetroBat's own scraper still works as before. Switch it off on Features.
- Steam on this computer is on the Games tab now, with the other places games come from.
- The installer's mage stands at the end of each bar while it fills, instead of riding it.

**Games tab**
- Downloads show real progress that moves smoothly, with speed and time left. The banner at the top fills for real while something downloads or uploads.
- Less freezing: starting, finishing or reordering a download only redraws that game and the download line, and a console's games are only built when you first open it.

**Tidier pages**
- Help is just Help now: the website, what's new, Send feedback and updates.
- How this setup works is rewritten for how the wizard works today (with a part for coding nerds), and opens in its own window from the What the Wizard is box.
- Set this computer up moved to Settings, This computer. Add a shortcut to a game moved to Features. Make this drive R: moved next to the other several-computers settings. Rename the button is gone from the window (Buttons\Rename The Wizard Button.bat still does it).

**Admins**
- The ScreenScraper card says whether the login really reached the friends store, instead of saying it was shared when it was only saved on this drive.
- Phone pings say what kind of report it is and who sent it.

**Taken out**
- Separate saves per person. It was never switched on, and everybody shares the drive's saves.

## Admin tools refresh (2026-10-26) - no player update

Only the Admin tab's files changed, so the wizard stays 3.2.0 and players are offered nothing.
- Publish games: folder games now find their name, players, description, box art and video preview from RetroBat, like every other game.
- A game is never listed twice: publishing a game again (even under a new name) replaces its old entry, picture, video and file, and every publish ends with a tidy that clears any duplicate or stray upload.
- Publishing the same folder game again no longer re-uploads it.
- The game picker has a console search box and a Select all / Clear all button.

## 3.2.0 (2026-10-31) - the tidy house

**The wizard's folder**
- The wizard's folder is now RetroBat\_Wizard, sorted into eight rooms: Program, Settings, People, Backups, Buttons, Apps, Owner and Cache. START HERE.txt explains each one.
- The move happens by itself the first time the wizard opens after the update. Every button, desktop icon and shortcut is pointed at the new place, and nothing is deleted.

**Setting up**
- The installer is a single file that runs straight from the zip, and finishes a setup that was cut off part way.
- A new setup starts with the shared ScreenScraper login already filled in (admins: press Share my ScreenScraper login once on the Admin page).
- Breath of the Wild gets Vulkan and background shader building on new setups; the Set up Breath of the Wild button adds them on older ones.
- Setup and help no longer assume RetroBat is on an external drive.

**Online library**
- Add as many games as you like: they wait in a line and two download at a time. Move one up or take it out of the line.
- Games made of several files (.cue with .bin tracks, .gdi, .m3u multi-disc) and whole-folder games (PS3, Wii U) can be shared now. They need wizard 3.2 to download.
- Admins: add more games to the upload queue while it is already going, and A folder game publishes a game that is a folder.

**Other**
- Health page: Look for missing games finds games RetroBat is not showing (wrong console folder, a file type that console does not read, hidden) and fixes them where it is safe.
- Family-friendly lists: search the games on this setup instead of typing the name.
- The theme picker is back in the website's settings.

## 3.1.0 (2026-10-25) - the polish round

**Setting up**
- The installer finds RetroBat by itself, names each step as it goes, and closes when it is done.
- Every setup question has a Back button.
- Setup asks where RetroBat lives: on a drive you carry about, or on this computer. On this computer, the drive-letter and several-computers parts stay out of the way.
- A new setup starts with good RetroBat settings: no menu music, only the All games, 2-player and 4-player collections, grid views, and box art found by itself.

**Playing**
- Flash, point-and-click and browser games say first how the controller works in them, with Continue to the game, Back, or X to change the buttons right there.
- Which key each controller button presses in a keyboard game: a default for everybody, and each person can have their own. Every keyboard game in one list: Controllers, Keyboard game buttons.
- Family-friendly (Features page): hides M-rated games from RetroBat, the online library and Jump in. Add your own games or let one through on Settings, This setup.
- Wii games that also work with a normal controller ask first; a controller skips the Wii Menu.
- The couch mouse pop-up has new pictures, says Controller, and sits in the corner out of the way.
- Bring your own Wii Menu: Settings, This setup, Wii Menu.
- A Controllers window: every controller, what it is pressing, and a Buzz button that shakes it so you can find it.

**The wizard**
- Its own title bar that blends into the window, with gold minimise, full screen and close buttons that glow (red for close).
- New page pictures: a chest that tries to open, two friends who shake hands, a spinning star globe, crisper gears, a key that spins, and rune switches that light up.
- Move around the wizard while it works. A bar at the top shows everything that is going, with how far along it is. Closing or PLAY asks first; uploads and downloads can carry on while you play, and the wizard closes itself when they finish.
- Forgot your password? Ask from the login box, and an admin can reset it.
- New pictures for profiles and machines: Wii Remote, Wii U GamePad, Xbox, PlayStation and more.
- Zoom and move your own profile picture.
- Play time and favourite stars follow the person who is playing, not the drive.
- Pick an accent colour (gold, blue, violet or rose) under Theme.
- Saves: Export saves packs every save into one file; Import saves brings them back (with a safety copy first). Installed game updates and DLC are left out, so it is quick.
- The online library is grouped by company, each game opens for a closer look, there is a Request a game button, and downloads show how far they have got.
- Stable or Dev: the page says which one this setup runs, and one press switches.

**For admins**
- The admin tools are their own download now: ordinary setups never get them, and an admin gets them with one button on the Admin page.
- Uploads try again by themselves when the connection drops, show speed and time left, and are checked against the file on your drive.
- Rearrange or cross off games before and during publishing.
- Share a ScreenScraper login with new setups.

## 3.0.0 (2026-10-14) - the new look

**The wizard**
- A whole new look: a home screen with PLAY and big tiles, a side bar on every other page, and one Settings page for this computer, this drive, and health checks.
- New name and fire: "THE RETROBAT WIZARD", with flames that rise.
- New pixel icons that move: a chest for Games, a crystal ball for Social, a mirror for Play online, potions for Saves, gold gears for Settings.
- Light, dark, or follow Windows, for every window the drive opens. Pick it from Theme in the side bar.
- Gold and charcoal text boxes, buttons and floating scroll bars; a glowing amber highlight when you use a controller.
- Grows with the window, so full screen is easy to read from the couch.
- A ribbon along the bottom: drive health, who is playing, this computer, and the version, each one clickable.
- Social: one pencil edits your whole profile (picture, name, status, a short line).
- Help: a new page with the website, what changed, and one place to send feedback.

**Games**
- Wii U: every game opens on a controller screen. Party games ask Wii Remotes or Pro Controller; GamePad games say what they need.
- Wii U games that use the GamePad screen: push in the left stick for a mouse on the right stick (push it in to tap).
- Wii U games now open in front of RetroBat, not behind it.
- Flash and browser games can have their own keyboard layout on the controller.
- Browser games open full screen; app games (like New Club Penguin) download once and live on the drive.
- Player counts for every game, including handhelds and Steam.
- Steam: a clearer setup that checks Steam really sees the drive.
- The online library takes games bigger than 2 GB (they go up in pieces and come back as one).

**Fixes**
- A save with a very long file name (Paper Mario: Color Splash) is now backed up.
- The rename button also renames the icons on the computer.

**For admins**
- The admin tools are their own download now: ordinary setups never get them, and an admin gets them with one button on the Admin page.
- The Admin page refreshes itself when opened.
