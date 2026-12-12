# How it is built

A Swift package with two parts. `SnowCore` holds the logic and has no user interface, so it can be unit-tested; `Snowdrift` is the app.

| Component | File | Job |
|---|---|---|
| `WindowTracker` | `Sources/SnowCore/WindowTracker.swift` | Reads the window list and reports what moved, appeared or closed. Reads often while you are dragging something, and as rarely as every two seconds when nothing is happening. |
| `PhysicsSurfaces` | `Sources/SnowCore/PhysicsSurfaces.swift` | Turns the window list into the edges things can land on, leaving out the parts hidden by windows in front. |
| `SnowSimulation`, `DriftSimulation`, `RainField`, `HailField`, `FireflySwarm`, `MeteorShower` | `Sources/SnowCore/` | The weather itself: where every flake, leaf, drop, hailstone, firefly and shooting star is, and how the piles build and fall. |
| `Wind` | `Sources/SnowCore/Wind.swift` | The steady wind, its small gusts, and the squalls that come through every so often. |
| `WeatherScene`, `WeatherForecaster`, `Season` | `Sources/SnowCore/WeatherScene.swift` | The scenes and what each sets, and when the weather changes by itself and what to. |
| `LedgeMotion`, `RestingLoad` | `Sources/SnowCore/LedgePhysics.swift` | How fast a window top is really moving, worked out from where the window list says it is, and how what lies on it holds on, slides or is left in the air. |
| `ScalingHold` | `Sources/SnowCore/ScalingHold.swift` | Tells a window the system is shrinking for show (Mission Control and the like) from one that is really being resized, and reports it as still where it rested. |
| `Handover`, `Aftermath` | `Sources/SnowCore/Handover.swift` | What becomes of the things one kind of weather left lying when another takes over: what keeps, what freezes, what goes, and how fast. |
| `WaterFilm`, `GroundPuddles`, `RainWater` | `Sources/SnowCore/RainWater.swift` | Rain that has landed: the film on each edge, the puddles on the ground, what drips off the ends, and what a jerk throws off. |
| `EaveComputer`, `IcicleRow`, `IceField` | `Sources/SnowCore/Icicles.swift` | Where icicles can hang, how each grows and melts, and which of them break when their window is jerked. |
| `FrostPattern`, `Frost` | `Sources/SnowCore/FrostPattern.swift` | The frost in a corner of the screen: its shape, and how far it has crept in for how heavy the snow is. |
| `Ramp`, `SnowmanMelt`, `SnowCap` | `Sources/SnowCore/Ramp.swift` | A slow change with a start, an end and a pace, and the two things that use it most: a snowman melting and snow gathering on a hat. |
| `SnowmanBuild`, `Perching` | `Sources/SnowCore/SnowmanBuild.swift` | How a snowman is rolled together, and what a snowman let go in mid-air lands on. |
| `RolledSnowball`, `SnowballStack`, `SnowSweep`, `ThrownSnowball` | `Sources/SnowCore/Snowball.swift` | How a snowball grows and turns as it rolls, when the pointer is sweeping or pushing one, how a thrown one flies, and the rules for stacking three into a snowman. |
| `SnowballBody`, `SnowmanBalance`, `SnowballBurst` | `Sources/SnowCore/SnowballBody.swift` | One snowball as a thing with weight (falling, rolling, slowing, breaking), how a snowman rocks and when it goes over, and the lumps of snow a broken ball becomes. |
| `SnowballField` | `Sources/SnowCore/SnowballField.swift` | Every loose snowball and standing snowman together: what each is on, what runs into what, and what the edges moving under them do to them. |
| `PenguinMind`, `PenguinGround`, `PenguinSlide`, `PenguinFall`, `PenguinKnock` | `Sources/SnowCore/Penguin.swift` | What a penguin does next, where on its edge it can walk, how a belly slide and a fall go, and what a snowball does to it. |
| `SunTimes`, `DayPart`, `MoonPhase`, `SkyLook` | `Sources/SnowCore/Sky.swift` | Dawn, day, dusk and night by the clock, and the moon's phase from the date. |
| `PenguinHopPlanner`, `PenguinColony` | `Sources/SnowCore/PenguinColony.swift` | Where a penguin can jump to, and what penguins do because there are several of them: huddle, slide, sleep, leave footprints. |
| `Animal`, `AnimalPerches`, `FrogMind`, `ButterflyFlight`, `OwlGaze` | `Sources/SnowCore/Animals.swift` | Which animal goes with which weather, where it can stand, and what it does about the pointer. |
| `SnowmanOutfit`, `SnowmanDressing` | `Sources/SnowCore/SnowmanOutfit.swift` | What a snowman is wearing, and where on it each thing sits. |
| `SoundMix`, `SoundSynth` | `Sources/SnowCore/SoundDesign.swift` | How loud each sound is in each kind of weather, and the recipes the sounds are made from. |
| `Occasion`, `OccasionCalendar`, `OccasionProgramme` | `Sources/SnowCore/Occasions.swift` | The days the screen dresses up for, and what is on at a given moment. |
| `Igloo`, `KnockGame` | `Sources/SnowCore/Igloo.swift`, `SnowballGames.swift` | How an igloo goes up and when a penguin goes indoors; the tin cans and the skittles, what a snowball brings down, and the score. |
| `FlyBy`, `KiteFlight`, `PaperBoat` | `Sources/SnowCore/FlyBys.swift`, `WindToys.swift` | What flies past in which weather, how often and by what route; a kite on its string and a boat on its puddle. |
| `Postcard` | `Sources/SnowCore/Postcard.swift` | The layout of a postcard, the panes that stand in for windows, and what the file is called. |
| `WeatherPlace`, `WeatherReport`, `RealWeather`, `OpenMeteo` | `Sources/SnowCore/RealWeather.swift` | A town, what the weather service said about it, what that means for the weather on screen, and the two addresses that are asked. There is no networking here: that is `RealWeatherService`. |
| `Clouds`, `CloudCover`, `CloudLook` | `Sources/SnowCore/Clouds.swift` | How much cloud each kind of weather has and how dark it is, the order the clouds come and go in, and how fast they drift. |
| `SnowCondition`, `SnowTraits`, `Cornice` | `Sources/SnowCore/SnowCondition.swift` | What the snow is like, powder, ordinary, wet or slush, as a table of how each behaves; which of them falls at a temperature; and how big an overhang is and how much snow is in it. The drifting itself is in `SnowPile` and `SnowSimulation`. |
| `Glass`, `GlassWeather`, `MistField` | `Sources/SnowCore/Glass.swift` | What each kind of weather does to the glass, the way one drop runs down it, and the mist: a grid of cells that a stroke wipes, a breath fills, and the weather brings back. |
| `Sandstorm`, `Dunes` | `Sources/SnowCore/Sand.swift` | What a sandstorm does that snow does not, how sand lies in dunes and ripples, and how it runs off an end in a stream. The falling and lying are snow's own machinery. |
| `Whirlwind`, `Whirlwinds` | `Sources/SnowCore/Whirlwind.swift` | Where a whirlwind runs and how fast, the shape of its funnel, and when it lifts what lies in its way. |
| `SkyCalendar`, `YearlyShower`, `Solstice`, `SkyNight` | `Sources/SnowCore/SkyCalendar.swift` | The yearly meteor showers, the solstices and the full moons, worked out from the date, and what the sky has in it on a given night. |
| `BirdMind`, `Birds`, `BirdShelter`, `BirdHop`, `Crumbs`, `BirdFlight` | `Sources/SnowCore/Birds.swift` | Which weather has birds, where one shelters, how it hops to crumbs, and how it flies in and away. |
| `FoxMind`, `FoxPounce`, `FoxTracks` | `Sources/SnowCore/Fox.swift` | What the fox does next, the arc of a dive into the snow, and where its prints fall. |
| `DuckFamily` | `Sources/SnowCore/Ducks.swift` | When a duck brings her ducklings to a puddle, how many, and how they keep in line. |
| `Garden` | `Sources/SnowCore/Garden.swift` | Where plants come up along an edge after rain, how each grows, and what frost and a shake do to them. |
| `IceRink` | `Sources/SnowCore/IceRink.swift` | A frozen puddle: how thick the ice is, what a snowball does to it, and a hole freezing over. |
| `PaperThrow`, `PaperFlight`, `PaperPlanes`, `Drift`, `Drifters` | `Sources/SnowCore/PaperPlane.swift`, `Drifters.swift` | How a paper plane is thrown and flies, glides, stalls, loops and turns; and the way bubbles and seeds drift and settle. |
| `SnowWork`, `SnowWorkSite`, `SnowWorkPlan` | `Sources/SnowCore/SnowWorks.swift` | The wall, the arch and the lantern: where each ball goes, how they go up, and what brings which of them down. |
| `Heat`, `HeatSource` | `Sources/SnowCore/Heat.swift` | Where the campfire goes, how far warmth reaches, and how fast it melts what is near it. |
| `SnowMemory`, `KeptPile`, `Almanac`, `Sighting` | `Sources/SnowCore/SnowMemory.swift`, `Almanac.swift` | What is written down about the lying snow and when it is put back; how much falls while nobody is looking; and the almanac's records. |
| `ShortcutAction`, `ShortcutModifiers` | `Sources/SnowCore/Shortcuts.swift` | The things a keyboard shortcut can do, and the keys for each. |
| `Settings` | `Sources/SnowCore/Settings.swift` | Everything the user can choose, kept in `UserDefaults`. |
| `EffectEngine` | `Sources/Snowdrift/EffectEngine.swift` | The protocol each kind of weather implements (`SnowEffect`, which is also sleet and the sandstorm, `RainEffect`, which also keeps the ducks and the ice, `HailEffect`, `DriftEffect`, `FireflyEffect`, `MeteorEffect`, and `FogEffect`, `CloudyEffect`, `AuroraEffect` and `ClearSkyEffect` in `SceneryEffect.swift`). Each can also wind down: stop falling, and let what it left go at the pace the new weather sets. |
| `Sideshow`, `SideAct` | `Sources/Snowdrift/Sideshow.swift` | Everything on a screen that is not the weather itself: animals, games, fly-bys, occasions, the kite, and in version 4 the birds, the fox, the garden, whirlwinds, the sky's calendar, paper planes, bubbles and seeds, snow builds, the campfire and the lamp. Each is an act, put on and taken off as the settings and the weather change (`AnimalActs`, `GameActs`, `OccasionActs`, `FlyByActs`, `WindToyActs`, `BirdActs`, `FoxAct`, `GardenAct`, `WhirlwindAct`, `SkyActs`, `AirToyActs`, `SnowWorkActs`, `HeatActs`). |
| `CloudDeck` | `Sources/Snowdrift/CloudDeck.swift` | The clouds over one screen, behind the weather. They belong to the screen and not to any one kind of weather, which is what lets them carry on across a change of weather. |
| `GlassPane` | `Sources/Snowdrift/GlassPane.swift` | The drops and the mist on one screen, in front of the weather. It reads where the pointer is, and nothing else, to know where the mist has been wiped. |
| `SandHaze` | `Sources/Snowdrift/SandHaze.swift` | The haze a sandstorm drives across the screen. |
| `Keeper` | `Sources/Snowdrift/Keeper.swift` | Reads and writes the two small files: the lying snow and the almanac. Nothing else in the app writes either. |
| `AlmanacView`, `AlmanacWindowController` | `Sources/Snowdrift/AlmanacView.swift` | The almanac's page, written in SwiftUI. |
| `SoundPlayer` | `Sources/Snowdrift/SoundPlayer.swift` | Makes the sounds the first time they are wanted and plays them; stops the audio engine whenever there is nothing to hear. |
| `PostcardMaker` | `Sources/Snowdrift/PostcardMaker.swift` | Composes a postcard away from the main thread and writes it. |
| `RealWeatherService` | `Sources/Snowdrift/RealWeatherService.swift` | The only code in the app that touches the network: asks the weather service on a timer, and only while it is wanted. |
| `SnowmanStage` | `Sources/Snowdrift/SnowmanStage.swift` | The snowmen and loose snowballs: small windows of their own that can be picked up, and that follow whatever they stand on. Draws what `SnowballField` works out. |
| `PenguinStage`, `PenguinFigure` | `Sources/Snowdrift/` | The penguins: all of those on a screen are layers in one see-through window the size of the screen, which takes a click only where a penguin is drawn. |
| `Drips`, `SnowCapLayer` | `Sources/Snowdrift/` | Draw the drops and broken icicles that fall, and the snow on a hat or a head. |
| `HotKeys` | `Sources/Snowdrift/HotKeys.swift` | Registers the keyboard shortcuts with macOS and reports when one is pressed. |
| `OverlayWindowController` | `Sources/Snowdrift/OverlayWindowController.swift` | One transparent, click-through window per screen, above other windows and on every Space. Keeps what lies on a window that is being dragged in step with it, frame by frame. When the weather changes it keeps the old kind on screen under the new one until it has nothing left to show. |
| `OverlayManager` | `Sources/Snowdrift/OverlayManager.swift` | Keeps one overlay per screen, and decides when to run, ease off or pause. |
| `MenuBarController` | `Sources/Snowdrift/MenuBarController.swift` | The menu bar icon and its menu. |
| `SettingsView`, `SettingsWindowController` | `Sources/Snowdrift/` | The settings window, written in SwiftUI. |
| `Localizer` | `Sources/Snowdrift/Localizer.swift` | Supplies the app's words in the language in use. |

**Drawing.** Each particle is a Core Animation layer handed its whole path once; the system's compositor then moves it on the GPU. The app's own code wakes about 30 times a second (15 on battery) only to plan what comes next. This was chosen by measurement: on an Apple silicon MacBook, snow at full strength used between 2.4% and 2.8% of one processor core this way, against about 11.5% with SpriteKit at 60 frames a second and 3.6% with a Metal view at 30.

The one thing placed in every frame is what lies on a window while that window is being dragged: the window list is read too seldom for it to keep up otherwise. On the same MacBook, snow at its ordinary strength with the extras off used 1.0% of one core, 1.5% while a mouse button was held, and 2.6% for as long as a window was actually being dragged.

Snowballs and snowmen are the other exception, and only while one of them is moving: a clock ticks 60 times a second to work out and place whatever is rolling, flying or rocking, and stops the moment everything is at rest. Standing still they cost nothing: with a snowman and two snowballs on screen the app used the same as with snow alone, about 1%.

Moving, they cost more than the weather does, because each is a small window of its own and macOS charges far more for moving a window than for moving a layer. The charge is per frame, not per piece: one moving snowball costs nearly as much as three. Measured on the same MacBook, for as long as each lasted:

| What was going on | Share of one core |
|---|---|
| Snow alone, or snow with a snowman and two snowballs at rest | about 1% |
| A snowman rocking | 2.5% |
| Flurries of thrown snowballs, one after another | about 3% |
| A snowball rolling | 5.6 to 5.8% |
| Dragging a window with snow on it | 3.3% |
| Dragging a window with a snowman or snowball riding on it | 6.8 to 8.6% |

These were taken with the screen locked, which is when the Mac was free to measure on; the app was told to carry on as if it were not.

Penguins were built the other way on purpose. All of them on a screen are layers in a single window that never moves, and everything they do, walking, sliding, falling, is an animation the system plays. A timer looks at them ten times a second to decide what each does next, and stops while the weather is paused. The figures for version 2, on the same MacBook:

| What was going on | Share of one core |
|---|---|
| Snow alone | 0.85% |
| Snow with six penguins walking about | 1.0% |
| Hail at its ordinary strength, and at its heaviest | 0.7%, 1.15% |
| Snow lying deep on a window, before, during and after a squall | 0.9%, 1.25%, 1.0% |
| Dragging a window with snow on it, without and with a penguin riding on it | 3.1%, 3.75% |

These too were taken with the screen locked. Snow alone, six penguins, and hail were then measured again with the screen unlocked and in use, and came to 0.8%, 1.0% and 0.5%.

Round one of version 3 keeps to the same way of drawing. The water on an edge is one shape, redrawn when the water has changed and at most twice a second unless the window is jerked. The icicles under a window are one shape, redrawn only when one of them grows, melts or breaks, and moved with the window. Frost is drawn once, in bands from each corner outwards, and growing it is a matter of fading the next band in. Drops and broken icicles in the air are layers handed their whole path once, like every flake. A snowman melting, a puddle drying and snow gathering on a hat are each a single animation from how things stand to how they will end; a timer looks in once a second, and only while a snowman is melting, drying up or growing back.

It was measured on a different day and in a different way from the tables above: with the screen unlocked and the Mac in use and running on its battery, each figure being the app's share of one core over thirty seconds, and with a copy of the 2.0.0 build measured the same way alongside. The app was told to behave as it does on mains power, with all of the snow at 60 frames a second. On that day everything read about three times the earlier figures, version 2.0.0 included, and why was not found out. So only the comparison between the two columns means anything, and even that loosely: the same thing measured a few minutes apart differed by up to 0.4 of a point.

| What was going on | Version 2.0.0 | With round one |
|---|---|---|
| Snow alone | 2.6% | 2.7 to 3.3% |
| Snow lying deep on a window, with icicles under it in round one | 2.5 to 3.1% | 2.6 to 3.5% |
| A blizzard, with frost and icicles in round one | 3.3% | 3.3% |
| Rain, with water on every edge and in the puddles in round one | 1.2% | 1.5 to 1.6% |
| Rain turning to snow | 3.6% | 3.7 to 3.8% |
| Snow turning to rain, with two snowmen melting and a penguin leaving | not measured | 3.3 to 3.4% |

On those figures round one adds somewhere between nothing and a third of a point, most clearly in rain, where there is now water to keep. They also put the heavier snow scenes above the 3% this app aims to stay under, in both builds, on that day; in the earlier tables the same scenes read about 1%. At the pace the app really keeps on battery, half the snow at 30 frames a second, it read 1.5% for snow alone, 1.6% for deep snow with icicles, 1.8% for a thaw and 1.2% for rain with water. Nothing was measured on mains power.

The rest of version 3 keeps to the same way of drawing. Fog, the northern lights and a clear sky are a handful of pictures set drifting once and looked in on once a second. Animals, games, fly-bys, fireworks, balloons and the lantern string are layers in the weather's own window, each handed its movement as an animation and woken a few times a second: eight for a frog or the hedgehog, six for butterflies and the owl, four for fireworks, once for something flying past. Sounds run an audio engine only while there is something to hear. Real weather does nothing between one question and the next: the timer that already looks once a minute for the other kinds of automatic weather sees whether twenty have passed.

The kite is the one new thing placed in every frame, and only while the pointer or the kite is moving: the hand that holds it is the pointer, and the string has to stay in it. Hanging still, it is looked at a few times a second.

All of version 3 was measured on the day it was finished, this time on mains power, with the screen unlocked and the Mac in use: each figure is the app's share of one core over 26 seconds, at the full pace of 60 frames a second, with a copy of the round-one build measured the same way in between. The same thing measured twice differed by up to half a point, so a difference smaller than that between the two columns means nothing.

| What was going on | Round-one build | Version 3.0.0 |
|---|---|---|
| Snow alone, nothing watching the pointer | 2.65%, 2.76% | 2.80%, 2.84% |
| Snow with Roll Snowballs with the Pointer on, and in version 3 Draw in the Snow | 2.84% | 2.95% |
| Snow a little heavier, with a steady wind | 2.68%, 3.18% | 3.22%, 3.22%; with Draw in the Snow on 3.45%, 3.60% |
| Rain | 1.34%, 1.38%, 1.50% | 1.61%, 1.61%, 1.65% |
| Autumn leaves | 0.88%, 1.00% | 1.23%, 1.34% with the hedgehog, 1.07% without |
| Clear sky, fog, northern lights | not there | 0.38%, 0.35%, 0.35% |
| Shooting stars with the owl; fireflies | not measured | 0.46%; 0.54% |
| Snow with the tin cans and the skittles standing | not there | 2.68% |
| Snow with a sleigh crossing twice | not measured | 2.95% |
| Snow with a kite hanging still, and with one following a pointer that never stops | not there | 3.03%, 4.64% |
| Rain with a paper boat afloat | not there | 1.65% |
| Rain with Sounds on | not there | 2.11% |
| Real weather showing the snow it was told of | not there | 3.26%, as for the heavier snow with wind |

On those figures the new things cost little or nothing where they are standing by. Snow reads the same in both builds. Rain reads about a quarter of a point more, with or without the frogs and the boat: its puddles are now redrawn as they fill, which the earlier build failed to do. Leaves read a fifth to a third of a point more for the hedgehog. Draw in the Snow costs a fifth to two fifths of a point when nothing else is watching the pointer, because the pointer then has to be watched twenty times a second, as Roll Snowballs with the Pointer has always needed. Sounds cost about half a point while they play. A kite in the hand of a pointer that keeps moving costs nearly two points for as long as it moves, which takes the app well past the 3% it aims to stay under; so does the heavier snow with wind, in both builds, as it did in the earlier table. The three new kinds of weather are the cheapest the app has. Nothing was measured on battery this time, with a second screen, or with a real hand on the mouse.

Round one of version 4 keeps to the same way of drawing, with one exception. The clouds are ten or so pictures, each set drifting once and looked in on once a second, only so that a sky that has cleared can be put away. A drop on the glass is a layer handed its whole life when it lands: how long it sits and when it dries. One that runs is handed its whole run at once, pauses and all, with its trail a line drawn out behind it that fades; the glass is looked at twice a second to see whether the next is due. Sleet is snow's own machinery with some of what falls drawn as streaks, and drifting and the kinds of snow are arithmetic on piles that were being redrawn as they grew anyway.

The exception is the mist, the first thing in the app that is made pixel by pixel. It is a grid of cells three points across, each holding how much mist is there. The pointer's strokes and a breath change the cells, and the weather brings them back, one small step a second. What is shown is a picture of the cells, and it has to be made again wherever they change. Bringing down what that costs took several goes, each found by profiling the one before (`sample`, which comes with macOS, was enough). The yardstick was rain with a stand-in pointer that never stops, which version 3.0.0 did at 1.7 to 1.8%:

| How the mist was drawn | Rain, wiped without a stop |
|---|---|
| One picture the size of the screen, made again at every stroke | 5.8% |
| A patchwork of 77 pictures, each 48 cells across, only those a stroke touches made again | 4.4% |
| The pictures made in the screen's own colours, and handed over along with the weather's own changes | 3.0 to 3.3% |

Three things were learnt, and they would hold for anything else drawn this way. Core Animation matches the colours of every picture it is handed to the screen's, on the processor, unless the picture is in the screen's colours already. Everything handed to the screen costs a fixed amount however little is in it, because the system looks through every layer that is on the move each time, and in rain that is six hundred of them; so what the mist changes is sent with what the rain changes whenever both fall on the same tick. And it appears that a waking that touches the layers at all, even to read their clock, is charged that amount too: sending the picture less often, without waking less often, saved nothing that could be measured. So it is how often the app wakes and repaints that costs, far more than what it paints.

That set the pace of the mist as it is now. In fog, where the mist is thickest and little else is moving, the pointer is looked for twenty times a second and the picture is brought up to date every time. In snow, sleet and falling leaves, which wake the screen that often anyway, the pointer is looked for as often and the picture brought up to date ten times a second. In rain and hail, which are woken five times a second, the pointer is looked for ten times a second. Everywhere the stroke is wiped as a curve through the last three places the pointer was seen, so that a loop drawn quickly comes out round and not with corners.

Round one was measured on the day it was finished, on battery, with the app told to behave as it does on mains power: the full pace of 60 frames a second. Each figure is the app's share of one core over 26 seconds, with a copy of version 3.0.0 measured the same way in between. The screen was locked for some of the runs and unlocked for others. The same thing measured twice differed by up to half a point, so a smaller difference between the two columns means nothing.

| What was going on | Version 3.0.0 | With round one of version 4 |
|---|---|---|
| Snow | 2.99%, 3.11% | 3.15%, 3.34% |
| Snow with a steady wind, which in round one drifts it | 3.14% | 3.29% |
| Rain | 1.15%, 1.15% | 1.30%, 1.34% |
| Hail | 1.46% | 1.80% |
| Fog | 0.54% | 0.58% |
| A clear sky | 0.42% | 0.54% |
| Sleet | not there | 2.49% |
| Clouds as the weather | not there | 0.50% |
| A clear sky, breathed on three times | not there | 0.92% |
| Rain, with a pointer that never stops | 2.19%, 2.22%, 2.26% | 3.06%, 3.22%, 3.64%; with Misted Glass off 2.30% |
| Hail, with the same pointer | 2.45% | 3.14% |
| Snow, with the same pointer | 3.03%, 3.45%, 3.49% | 4.14%, 4.22% |
| Sleet, with the same pointer | not there | 4.14% |
| Fog, with the same pointer | 1.23% | 2.30%, 2.61% |

On those figures round one costs little while the pointer is at rest: nothing that can be told from the noise in snow, fog and a clear sky, about a fifth of a point in rain and a third in hail, for the clouds, the drops and the mist together. Drifting and the kinds of snow cost nothing that can be measured. The app holds up to 16 megabytes more than it did, 77 to 97 against 73 to 83, most of it the pictures of the clouds.

The mist is what costs, and only while the pointer is moving through it: about a point in rain, a point or a little more in fog, and three quarters of a point in snow and hail. That takes rain to about the 3% this app aims to stay under, and sleet and snow, which was at it or over it already, to about 4%. The pointer in those five rows never stopped for half a minute, which no hand does: they are the worst that can happen, not what an hour's work costs. With Misted Glass off the cost is gone. The stand-in pointer itself accounts for about half a point in both columns of those rows, because it was given a new place forty times a second so that every look would find it moved.

Not measured: the pace the app really keeps on battery, mains power itself, a second screen, and a real hand on the mouse. The figures for wiping were taken before one last change, which brings forward the first look after the pointer sets off and alters nothing else.

The rest of version 4 keeps to the same way of drawing. The sandstorm is snow's own machinery with sand for flakes, and its haze a few pictures set drifting once. A whirlwind's funnel is handed its run along the edge whole, and what it lifts is handed its flight like any flake. The birds, the fox, the ducks, the paper planes, bubbles and seeds, the snow builds and the campfire are layers in the weather's own window, each handed its movement as an animation and woken no more often than it needs: the birds four times a second while they are about; the fox four, or eight while it trots or dives; a whirlwind eight while it runs; a plane in the air four; bubbles and seeds in the air ten, so that a touch is not missed; a snow build ten while it goes up and once a second once it stands; the garden once a second while it grows, and not at all once it has grown. The sky's calendar looks in once a second on the night of a shower, and twice while the full moon glints on the snow. A plane, a seed or a bubble that is lying is looked at twice a second, and more often only while the pointer is near it. What is lying is written to its file every five minutes, and the almanac a few seconds after it has something new.

The warm lamp is the third thing placed many times a second, after a dragged window and the kite: thirty times a second while the pointer is moving and for a moment after, so that the light keeps up with it. While the pointer is still it is looked at six times a second.

Rounds two and three were measured on the day they were finished, in the way round one was: the app's share of one core over 26 seconds at the full pace of 60 frames a second, with a copy of version 3.0.0 measured in turn. The conditions were not steady that day. The Mac was on mains power for most of the runs and on battery for the last, with the app told to behave as on mains, and the screen was unlocked for most of them, with someone at the Mac for some, and locked for the rest. It shows: version 3.0.0 doing the same thing read anything from 2.22% to 3.03%. So snow alone is given every time it was measured, and a difference of less than half a point means nothing.

| What was going on | Version 3.0.0 | Version 4.0.0 |
|---|---|---|
| Snow | 2.22%, 2.99%, 2.84%, 2.65%, 3.03% | 4.10%, 3.49%, 3.41%, 3.30%, 2.68% |
| Snow at night under a full moon, glinting on the snow | not there | 3.45% |
| Snow on the night of the Geminids, with their shooting stars | not there | 3.11% |
| Snow with a wall, an arch and a lantern going up and then standing, by night and by day | not there | 3.76%, 3.80% |
| Snow with paper planes, bubbles and seeds thrown every few seconds | not there | 3.68% |
| Rain | 1.61% | 1.69% |
| Autumn leaves | 1.27% | 1.38% |
| A clear sky with paper planes, bubbles and seeds thrown every few seconds | not there | 0.96% |

Earlier the same day, with the screen locked, the new build was measured with and without some of the new things:

| What was going on | Without it | With it |
|---|---|---|
| A sandstorm in place of snow | 3.41%, 3.11% | 3.18%, 3.34% |
| Snow with the campfire lit | 3.57%, 3.30% | 3.34% |
| Snow with the warm lamp on and the pointer still | 3.57%, 3.30% | 3.72% |
| A clear sky with the campfire lit | 0.54% | 0.54% |

And later, with the screen unlocked and the Mac on battery, with a stand-in pointer that never stopped:

| What was going on | Warm lamp off | Warm lamp on |
|---|---|---|
| A clear sky | 1.54% | 2.49% |
| Snow | 4.91% | 5.64% |

On those figures version 4 reads about half a point above version 3.0.0 in snow alone, a little more than round one did by itself. That takes snow to a little over the 3% this app aims to stay under, where version 3.0.0 was at it or a little under. One reading of 4.10% stands apart from the rest and was not explained. Nothing new costs more than the noise while it stands by: the sky's calendar, the snow builds, the campfire, the lamp with the pointer at rest, and a sandstorm in place of snow all read as snow alone does. The toys show only in a clear sky, where little else is going on: about four tenths of a point while they were being thrown without a break, which no hand does. Rain and leaves read the same in both builds. The warm lamp costs three quarters of a point to a point for as long as the pointer moves, about what the mist costs; like the campfire, it is off to begin with. The app holds up to 20 megabytes more than version 3.0.0 in snow, 94 to 98 against 76 to 82.

Not measured: the pace the app really keeps on battery, a second screen, and a real hand on the mouse.
