# Privacy and permissions

Snowdrift asks for **no permissions**: not Screen Recording, not Accessibility, not Input Monitoring, not Location Services, not the microphone.

It works entirely on your Mac, with one exception that is yours to choose: **Match Real Weather** asks a weather service on the internet, and is off to begin with. [What goes over the internet](#what-goes-over-the-internet), below, says exactly what that sends.

What it reads, all of it on your Mac:

| What | Why | How |
|---|---|---|
| Position, size and stacking order of on-screen windows | To know where snow and rain can land and where icicles can hang, and to keep them on a window that is being moved | The public window list (`CGWindowListCopyWindowInfo`), read a few times a second, and for a window that is moving right now the same call for that one window in every frame. Titles and contents are never read, which is why no Screen Recording permission is needed. |
| The Dock's size, position and number of icons | To estimate where the top of the Dock is | The Dock's own preferences and the list of running apps. The exact outline would need Accessibility permission, so it is estimated instead. |
| Power source and Low Power Mode | To ease off on battery | The system's power information |
| Where you click (left button only) | To throw a snowball there | Only while "Throw Snowballs on Click" is on and it is snowing. The click still goes to whatever you clicked. |
| That one of its own keyboard shortcuts was pressed | To throw a snowball, build a snowman and so on from any app | The shortcuts are registered with macOS as hot keys, and macOS tells the app only that one of them was pressed. Nothing else you type ever reaches the app, which is why no Input Monitoring or Accessibility permission is needed. Only while "Use keyboard shortcuts" is on. |
| Where the pointer is | So leaves scatter, fireflies gather, animals and birds notice it, snow rolls into snowballs or takes a furrow, the mist on the glass is wiped, a paper plane is flicked up, a bubble bursts and seeds lift, the warm lamp goes with it, a balloon pops, the lanterns make way, and a kite flies from it | While something that goes by the pointer is on and has something to do: "Weather Plays with the Pointer", in snow "Roll Snowballs with the Pointer" and "Draw in the Snow", "Misted Glass" while there is mist, "Warm Lamp under the Pointer", "Fly a Kite", a paper plane, bubbles or seeds that are out, or an occasion with balloons or lanterns out. The toys and the mist go by the pointer whatever "Weather Plays with the Pointer" says. Besides, while anything other than the weather itself is moving on a screen, such as an animal or a fly-by, where the pointer is is looked at each time it moves on, but used only for the things above. Its position and whether a mouse button is down are read up to 60 times a second; nothing about what it is over, and no keys. |
| Where the pointer is, while penguins are out | So a penguin stops and looks when the pointer comes close | Its position only, read ten times a second, and only while it is snowing and there is at least one penguin. A click on a penguin, and a drag that starts on one, go to the app, as with a snowman; every other click goes to whatever is under it. |
| The date, the hour, and the region set in System Settings | To choose weather that suits the season, to tell day from night, to work out the moon's phase, and to know when it is New Year, Ramadan or your own day | The region is used for one thing: to tell whether the seasons are the southern way round. Ramadan is read from the Mac's own Umm al-Qura calendar. None of it is looked up or sent anywhere. |
| The name of a town you type, and the position of the one you pick | To ask what the weather is there | Only if you choose Match Real Weather: see [What goes over the internet](#what-goes-over-the-internet). The app never asks macOS where the Mac is. |
| Your current wallpaper's file location | To put it back afterwards | Only while "Change Wallpaper with the Weather" is on |

What it stores:

- Settings, in `~/Library/Preferences/local.snowdrift.Snowdrift.plist`. Where each snowman and penguin stands is kept there too, with what each snowman is wearing, when the weather last changed by itself, your best scores at the snowball games, the date of your own day, and the town chosen for real weather (its name and its rounded position).
- Painted wallpapers, in `~/Library/Application Support/Snowdrift/Wallpapers` (created the first time you switch wallpapers on).
- Postcards, in `~/Library/Application Support/Snowdrift/Postcards` (created the first time you save one). They stay until you delete them.
- The snow that is lying, in `~/Library/Application Support/Snowdrift/lying-snow.json`, while **The Snow Remembers** is on: when it was written, the kind of weather, and how deep the snow, slush or sand lay along each edge, each edge known by what it belongs to: the Dock, the bottom of the screen, or a window, by the window's number, where its top edge was and how long it was. Nothing a window shows and no window's title is in it, because the app never has either. It is written every five minutes, when the Mac sleeps or is locked, and when the app quits, and it is removed then if the option is off or nothing of the kind is lying (see [The snow remembers, and the almanac](guide.md#the-snow-remembers-and-the-almanac)).
- The almanac, in `~/Library/Application Support/Snowdrift/almanac.json`: the deepest the snow has lain and on what day, how many snowmen have been built and when the last was, and the uncommon things that have been seen, with how often and when first and last. **Start Afresh**, on the almanac's page, empties it.

Sounds are made by the app and only played: nothing is recorded, and the microphone is never used.

## What goes over the internet

Nothing, unless you choose **Match Real Weather** under Automatic Weather. It is off to begin with, and until it is chosen and a town has been picked the app makes no network connection of any kind. There are no analytics, no telemetry, no update checks and no accounts, with or without it.

While it is chosen, this is all of it:

| What is sent | Where to | When |
|---|---|---|
| The name you typed, and which of its two languages the app is in, so the answers come named in it | Open-Meteo's place search, `geocoding-api.open-meteo.com` | Once each time you press **Find** |
| The chosen town's latitude and longitude, rounded to one decimal place, which is about ten kilometres | Open-Meteo's forecast service, `api.open-meteo.com` | About every twenty minutes while Match Real Weather is chosen and the weather is showing, and not while the weather is switched off or paused. Also once when you pick a town, and whenever you press **Ask Now** |

- **Nothing else of yours goes with it.** No account, no key, no name, and nothing that identifies the Mac or says how the app is set up. Each request carries the app's name, "Snowdrift", and that is all. No cookies are kept, nothing is stored on disk, and a redirect to any other address is refused.
- **Like any website, the service sees the internet address the request comes from,** and from that, roughly where the connection is. Open-Meteo's terms say its logs are deleted after 90 days. If that matters to you, name a town that is not yours, or leave the option off.
- **The app does not use Location Services.** It never asks macOS where you are, so there is no location prompt. The town is whatever you type.
- **macOS asks nothing** when an app makes an outgoing connection, so there is no prompt of any kind. A firewall of your own, such as Little Snitch, may ask; those two hosts are the only ones.
- **What comes back** is a weather code, the temperature, the wind, and the day's sunrise and sunset for that place. It sets the weather on screen and is not kept: the last answer is forgotten when the app quits or the town is changed.
- **The credit line,** "Weather data by Open-Meteo.com", in the menu and the settings window, opens that site in your browser if you click it. Nothing happens unless you do.

Choose anything else under Automatic Weather and the asking stops at once. The code that does the asking is all in `Sources/Snowdrift/RealWeatherService.swift`; nothing else in the app touches the network. To be certain it never does, whatever is chosen, start the app with `SNOWDRIFT_OFFLINE=1` in its environment.

To remove every trace: switch off Open at Login and the wallpaper option, quit, delete the app, then:

```bash
defaults delete local.snowdrift.Snowdrift
```

```bash
rm -rf ~/Library/Application\ Support/Snowdrift
```
