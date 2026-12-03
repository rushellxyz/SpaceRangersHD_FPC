Fork of [Space Rangers HD — Free Pascal Port](https://github.com/pakompom/SpaceRangersHD_FPC) with some personal enchancments

You still need to provide your own game ( --game-dir= on PC)

On phones it installs as separate app, you need to export your saves from old and import into new

All changes so far:
 - On mobile long hold to RMB (e.g. get prices preview, close info mark)
 - Saves sync, opening a game on PC starts a tcp server on 10255 and revelas code in window title, on android choose sync save, enter computer ip and code - copies saves from phone to computer and from computer to phones, chooses newest autosave and turnsave
 - Fixed crash caused by 24-bit PCM sound, idk random mod from universe uses it in `Sound.MusashiGunCharge`
