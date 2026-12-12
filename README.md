Fork of [Space Rangers HD — Free Pascal Port](https://github.com/pakompom/SpaceRangersHD_FPC) with some personal enchancments

You still need to provide your own game ( --game-dir= on PC)

[Android builds](BUILDING.md#android) support ARM64 and ARM32 devices running Android 8.0 or later.

On phones it installs as separate app, you need to export your saves from old and import into new

All changes so far:
 - On mobile long hold to RMB (e.g. get prices preview, close info mark)
 - Saves sync, opening a game on PC starts a tcp server on 10255 and revelas code in window title, on android choose sync save, enter computer ip and code - copies saves from phone to computer and from computer to phones, chooses newest autosave and turnsave
 - Fixed crash caused by 24-bit PCM sound, idk random mod from universe uses it in `Sound.MusashiGunCharge`
 - Health bar in top of screen, displays your current and maximum health, updates on begining and ending of turn, during turn animation (begining of turn) shows health by end of turn minus droid, after turn ends updates and displays plus droid heal (TODO test how that looks like in auto battle turn skip?)
 - Auto shoot at asteroids - enabled by default (can be disabled in settings), free non-rocket weapons will get aimed at asteroids
 - Text quests checkpoints: on every quest you are gived 1 checkpoint and 1 restore - place checkpoint, then you can use restore to return to it, everything restores, even random number generation, except, skiped days may restore incorrectly (if you place a checkpoint, then skip 3 days, then restore, then supposed to skip 5 days it instead skips 2, 3+2 total 5, correct) (if you place a checkpoint, then skip 3 days, then restore, then supposed to skip 1 day, it skips total of 3+0 days, incorrect)
 - Added pickup all items (.) on phones
 - Tried to speed up hyperjumps, removed artifical delay in resources reader (it was there since game was intended for single-core CPUs and spinning hard drives... Nowadays only slows down loading) and added speculative ahead-of-time turn caclulation (god im making up termins rn) [Difference](media/hyperjump.webm)
 - On phones - tap on equipment/item to select it and view description, only second click removes it
 - Full heal upon exiting black hole, my logic: theres always a health pack in every map, looking for it just is exasughting
 - Added crash troubleshoot guide, automaticly opens when you got crash on PC [Guide](TROUBLESHOOTING.txt)
 - Fix volume constantly hitting mixer limit and make that annoying creak in loud battles, especially useful if you play with EvoArmada (that mod that adds multiple shoots erp turn)
