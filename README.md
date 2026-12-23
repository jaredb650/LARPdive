<p align="center"><img src="docs/banner.png" alt="LARPdive. A man in goggles lies on his stomach on an office chair, pretending to skydive in front of a poster of the sky, while a fan blows in his face. His parachute is labeled COURSE and costs $997." width="100%"></p>

<p align="center">
<img alt="powered by natural intelligence" src="https://img.shields.io/badge/powered%20by-natural%20intelligence-35d6ff?style=for-the-badge&labelColor=0b1220">
<img alt="revenue $0.00" src="https://img.shields.io/badge/revenue-%240.00-e5243f?style=for-the-badge&labelColor=0b1220">
<img alt="usefulness 2%" src="https://img.shields.io/badge/usefulness-2%25-e5243f?style=for-the-badge&labelColor=0b1220">
<img alt="Mac only, macOS 26 or newer" src="https://img.shields.io/badge/Mac%20only-macOS%2026%2B-35d6ff?style=for-the-badge&labelColor=0b1220">
<a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-35d6ff?style=for-the-badge&labelColor=0b1220"></a>
</p>

<p align="center"><b><a href="#ok-jokes-over">What this really is</a> · <a href="#setup-guide">Setup guide</a> · <a href="#the-gestures">Gestures</a> · <a href="#voice-commands">Voice</a> · <a href="#make-it-yours">Make it yours</a></b></p>

# The computer, reimagined for people with a content calendar

Do you love agentic workflows? Is your Obsidian second brain bigger than your first one? Are you building a personal repository of context, for an agent, that maintains the repository?

Do you have 47 sub-agents and no customers?

**Then you are exactly the LARPer we built this for.**

LARPdive is an inferior way of using your computer. But you don't have to touch it, and that makes you cool.

![LARP mode running: a spinning globe, a founder heart rate monitor, and revenue at $0.00](docs/larp.gif)

## Our mission

As LARPers, we are committed to removing all friction between humans and technology. Keyboards are friction. Mice are friction. Knowing what you're doing is friction.

We eradicated all three.

Physically interfacing with a computer is a thing of the past. We can't say what replaces it, but there is a waitlist.

## Powered by NI (Natural Intelligence)

Other tools use artificial intelligence to run your computer for you. LARPdive leverages **NI**: you still do all the work, with your own brain and your own hands, except now it takes three times as long.

NI runs on snacks, so token costs stay at virtually zero. The one part that does use AI, voice commands, relies on local models you set up yourself. No subscription, no usage bill, no one to blame.

| | Skydive | LARPdive |
|---|---|---|
| Who does the work | An AI | You |
| Intelligence | Artificial | Natural (results vary) |
| What it burns | Tokens | Shoulders |
| Parachute | Included | $997, enrollment closes tonight |
| You look like a wizard | No | From behind, yes |

Can't spend the tokens on Skydive? Won't? Wave at your laptop and tell people you're in the beta.

## What our users are saying

> "Sir, I made you $30,000 this weekend."
>
> *My Jarvis. It's a text file.*

> "I replaced my whole team with LARPdive. It was me. I was the team. I'm so tired."
>
> *Founder, 11 agents, 0 customers*

> "He's been waving at Spotify for ten minutes."
>
> *Roommate*

## Pricing

| Free | Inner Circle |
|---|---|
| **$0** | **$997/month** |
| The whole thing | The whole thing |
| | I call you "king" |

Nobody is talking about this. You are already behind.

---

# OK, jokes over

**This is satire and a personal project. Everything above this line is made up, except LARP mode, which is sadly real.** There is no course, no beta, and those people don't exist.

It makes fun of the gurus with their "personal Jarvis": a flashy screen nobody can read, saying it made them $30,000 this weekend, so you'll buy the course. A lot of people who don't know what they're looking at are making money off people who know even less. LARPdive is that screen, except it admits it.

Under the joke there's a real app, for **Mac only**. The idea was to feel like Iron Man, swiping windows around and talking to the computer:

- Your webcam tracks your hands, and gestures click, scroll and move things.
- A voice transcriber, [Superwhisper](https://superwhisper.com), turns what you say into text, so it can mostly stand in for a keyboard.
- AI models running on your own Mac can carry out spoken commands like "open Spotify", and you can add your own.

Put together, you can get to pretty much any app or page without touching your computer. Standing across the room, raising a palm and scrolling by pinching the air is *really* fun.

**It's not going to replace your mouse and keyboard.** They're faster, they don't misread your hands, and there's less to remember. If someone tries to sell you something like this as the future of work, see above.

It's a neat, funny thing to play with. Some of it is buggy, and the gestures were made up along the way. Take it and run with it.

## Setup guide

There are two parts. **Part 1** gets you hand control and LARP mode, and takes about 15 minutes if you already have Xcode. **Part 2** adds dictation and voice commands, and needs a Mac with a lot of memory. You can stop after Part 1.

### What you need

| | Part 1: hands | Part 2: voice |
|---|---|---|
| Mac (no Windows or Linux) | Apple silicon, macOS 26 or newer | The same, with about 36 GB of memory to spare for the [models used here](#the-models) |
| Camera | The built-in one is fine | |
| Free space | About 15 GB, nearly all of it Xcode | 40 GB more |
| Apps | [Xcode](https://apps.apple.com/app/xcode/id497799835) 26 or newer (free) | [Superwhisper](https://superwhisper.com) and [Homebrew](https://brew.sh) |

There's nothing to download and double-click. You build the app yourself, which sounds scary but is four lines to paste.

### Part 1: hands

**1. Install Xcode** from the App Store. Open it once, accept the terms, and let it finish installing. You never have to look at it again.

**2. Build LARPdive.** Open the Terminal app, paste this and press Return:

```sh
git clone https://github.com/jaredb650/LARPdive.git
cd LARPdive
./build.sh
open MekaMode.app
```

It was called MekaMode before the LARPing got out of hand, so that's still the file's name. There's no window. Look for a ✋ in your menu bar, at the top right of the screen.

**3. Say yes to the permissions.** macOS asks for these the first time:

| It asks for | Why | What to do |
|---|---|---|
| **Camera** | To see your hands | Click Allow |
| **Accessibility** | To click, scroll and type for you | Click Open System Settings, and switch on LARPdive in the list (it may be called MekaMode) |
| **Documents** | To read what Superwhisper heard | Allow it if you're doing Part 2 |

If you said no by accident, they're all in System Settings › Privacy & Security.

**4. Get in position.** Sit or stand so the camera can see both hands, with light on you and not behind you. Start about an arm's length away.

**5. Try it in this order.** Open a long web page first. A small panel on screen shows what it thinks your hand is doing, so keep an eye on it.

1. Hold up an open hand ✋. A big circle appears and follows it.
2. Pinch 🤏 and move your hand up and down. The page scrolls.
3. Open your hand, then close it ✊ over a link. The circle locks.
4. Open your hand again ✋ and move a little until the link lights up. Pinch 🤏. You clicked it.
5. Hold up one open palm ✋ and point ☝️ with the other hand. Pinch the *palm* hand to click right where you point.
6. Press `⌃⌥L`. Welcome to LARP mode.

**6. Know how to stop it.** Touch your mouse or keyboard and it backs off. `⌃⌥M` turns it off, camera included.

### Part 2: voice

This adds two things: **dictation** (talk instead of typing) and **commands** ("open Spotify"). If you only want dictation, do step 1 and stop there.

**1. Set up Superwhisper.** [Install it](https://superwhisper.com), go through its setup, dictate something once to check that it works, and leave it open. Click into any text box, hold up a 🤙, talk, and do 🤙 again. Your words should appear.

**2. Run the voice setup.** It downloads 33 GB, so start it before you go do something else:

```sh
brew install uv
cd ~/LARPdive
./setup-voice.sh
```

That's if you built it in your home folder. If not, `cd` to wherever you put it. The script adds a mode called Meka Commands to Superwhisper, and downloads the [two AI models](#the-models). If it stops halfway, run it again and it picks up from there.

**3. Turn LARPdive off and on** with `⌃⌥M`, so it loads the models.

**4. Check the models before you wave at anything.** This only prints what they understood. It doesn't do it:

```sh
MekaMode.app/Contents/MacOS/MekaMode --plan "open Spotify" "scroll some reels"
```

**5. Give a command.** Hold up one palm and point with the other hand. Close the palm hand ✊, draw a line down with your finger, and open it again ✋. Say "open Spotify", then 🤙. A card shows what it understood, and it does it.

### When it doesn't work

| Problem | Try this |
|---|---|
| "Access needed" on the panel | Switch LARPdive on in System Settings › Privacy & Security › Accessibility. If it's already on, switch it off and on |
| Nothing happens when I raise my hand | Is there a ✋ in the menu bar? Press `⌃⌥M`. Close other apps using the camera, and turn on a light |
| It sees my hand but clicks the wrong thing | Open your hand all the way between moves, and don't aim your fingers straight at the camera |
| "Superwhisper isn't open" | Open it, and leave it running |
| "Superwhisper has no “Meka Commands” mode" | Run `./setup-voice.sh` again, then quit and reopen Superwhisper |
| "The voice model didn't answer" | It may still be loading, so try again in a few seconds. If it keeps happening, run `./setup-voice.sh` again |
| My Mac got very slow | The models need about 36 GB of memory. Turn LARPdive off with `⌃⌥M` to get it back |
| `./build.sh` fails | Open Xcode once and accept its terms. If it still fails, run `sudo xcode-select -s /Applications/Xcode.app` |

**To update it later:** `git pull`, then `./build.sh`, then quit and open the app again.

**To get rid of it:** quit it from the menu bar, delete the `LARPdive` folder, `~/Library/Application Support/MekaMode` (the models) and `~/Library/Logs/MekaMode` (hand recordings).

### Shortcuts

| | |
|---|---|
| `⌃⌥M` | LARPdive on or off |
| `⌃⌥L` | LARP mode on or off: the giant HUD, the beeps, and a robot lady narrating your life. The numbers are your Mac's real ones, apart from Usefulness and Revenue, which are only emotionally real |

## The gestures

Hold up an open hand to wake it. A small panel on screen always says what it thinks you're doing. Touching the mouse or keyboard takes over right away.

### Anytime: 👎 means no

| Do this | What happens |
|---|---|
| 👎 Hold it for half a second | Presses Escape. If you're dictating, it throws the recording away so you can start over |
| 👎 👎 Twice in a row | Deletes everything in the text box you're in. Swipe ↑ to undo |

### One hand

| Do this | What happens |
|---|---|
| ✋ Move an open hand | Moves a big circle around the screen |
| ✋ → ✊ Close it | Locks the circle there |
| ✊ → ✋ Open it again | Aims inside the circle. Things you can click light up |
| 🤏 Pinch, or ✊ again | Clicks. Do it twice for a double-click |
| 🤏 Pinch and move, with no circle locked | Scrolls. Let go while moving and it glides |
| 🤙 Hold the phone sign | Starts dictating into a text box. 🤙 again to finish |

| ✋ Placing the circle | ✋ again, aiming inside it |
|---|---|
| ![A large circle on a web page with a small aiming mark in its middle. The panel says Position, make a fist to lock the zone.](docs/circle.png) | ![The locked circle has turned green, every button inside it is outlined, and one is highlighted. The panel says Aim, pinch or make a fist to click.](docs/aim.png) |

**The circle's size follows your hand.** Move closer to the camera to cover a wider area. Pull your hand back for a small circle you can place and aim with more finesse.

| Hand further away | Hand closer |
|---|---|
| ![A small circle around a couple of buttons](docs/far.png) | ![A circle around the whole page](docs/near.png) |

Changed your mind? Move your hand out of the locked circle, or give it a 👎.

### Two hands: gesture mode

Hold up one open palm and point with the other hand. A dot follows your fingertip.

| Do this | What happens |
|---|---|
| 🤏 Pinch the **palm** hand | Clicks exactly on the dot |
| 🤏 Pinch the **pointing** hand and drag sideways | Switches desktops, like a trackpad swipe |
| ✊ Close the palm hand, draw a line with the finger, open it again | ← Enter, → delete a word, ↑ undo, ↓ voice command |

| ✋☝️ Pointing | ✊☝️ Drawing a line down |
|---|---|
| ![A small green dot on a button. The panel says Pointer, pinch to click, fist to draw.](docs/pointer.png) | ![A red line drawn down the screen, ending in a red dot. The panel says Drawing, open your hand to finish.](docs/draw.png) |

### Two open palms

| Do this | What happens |
|---|---|
| ✋✋ Spread them apart | Shows all your windows. Close your fist over one to grab it |
| ✋✋ Bring them together | Goes back |

### Why are there two ways to click?

**Lock-on** is the guided missile. You pick an area, and it pulls you toward the buttons inside it. It takes more steps, but it's steadier.

**Pointing** is for precision: a tiny target, something lock-on can't see, or a lot of clicks in a row.

### Things to know before you blame yourself

- **Don't point straight at the camera.** It's one flat camera with no depth, so your finger disappears into your fist. Point off at an angle and it feels great.
- **Same with pinching.** If your fingertips face the lens, it can't see them touch.
- **Open your hand fully between moves.** It waits for an open hand before it looks for the next thing. This is the clunky part.
- **It can shake, or misread a line you draw.** Good light and going a bit slower help.

You do get into a flow after a while. Then you mix up two gestures and close your fist at nothing.

## Voice commands

[Part 2 of the setup](#part-2-voice) turns these on. Not everything needs its own hand sign, so in gesture mode you can swipe ↓, say what you want, and make a 🤙 when you're done.

| Say something like | |
|---|---|
| "Open Spotify", "quit Notes", "hide this" | Apps |
| "Put Chrome on the left and Notes on the right", "full screen" | Windows and tabs |
| "Louder", "mute", "skip this song" | Sound and music |
| "Go to reddit.com", "look up pizza dough" | Web |
| "Go to Instagram and open my DMs" | Several steps. The model reads what's on screen and clicks through it. Slow, and it does get lost |
| "Engage LARP mode" | You know what this does |
| "Scroll reels" | See below |

One simple command runs by itself after 2 seconds, unless you give it a 👎. Anything bigger, or anything that closes something, waits for your 👍.

<p align="center"><img src="docs/card.png" width="640" alt="A card on screen: You said open Spotify. Open Spotify. A bar fills up, labeled thumb down to cancel."></p>

### Reels mode

You can force your computer to watch Instagram Reels so you don't have to. It opens Instagram, turns the sound on and scrolls to the next reel every few seconds.

👎 skips · 👍 likes · open ✋, close it to ✊ and hold: stops

> [!WARNING]
> This was built as a joke. It's technically a bot using Instagram's website, which may break their terms of use. There's no promise they're cool with it, and nobody here is responsible for what happens to your account. You don't have to use it.

### The models

```mermaid
flowchart LR
    V["🎙️ Your voice"] --> W["Superwhisper"] --> S["Small, fast model"]
    S -- "sure" --> D["Does it"]
    S -- "not sure" --> B["Big, slower model"] --> D
```

The small model answers right away when a command is obvious. If it isn't at least 80% sure, the big one takes over. The big one also does anything that means clicking around inside an app.

| | Model | Download |
|---|---|---|
| Small | [Qwen3.5 4B](https://huggingface.co/mlx-community/Qwen3.5-4B-MLX-4bit) | 3 GB |
| Big | [Qwen4 35B Chiseled](https://huggingface.co/WarCollarIndustries/Qwen4-35B-A3B-Chiseled-MLX), an "abliterated" version, which means it was changed to refuse less | 32 GB |

Together they use about **36 GB of memory**. In exchange, you can tell an agent to perform extremely rudimentary computer tasks. Or scroll reels.

This is not the smartest setup, and for most people, setting aside that much memory for voice commands makes no sense. These just happened to be on hand and worked well enough. A smaller model would probably do almost as well, maybe better, but that hasn't been tested. Try whatever you think should work.

The models aren't part of this repo. The setup script downloads them from the people who made them, under their licenses. The big one comes with its own Python code for reading text, and LARPdive runs it. Have a look at it first if that bothers you.

<details>
<summary><b>Use a different model, or a cloud one like Claude or GPT</b></summary>

This has only been tried with the two models above, so there's no settings page and no promises. But the models live in one file, [`brain.py`](brain.py), and the app only talks to it in lines of JSON:

```
app → {"apps": ["Notes", "Spotify"]}          once, at the start
app → {"said": "open spotify"}                → {"answer": "open Spotify", "sure": 0.99}
app → {"screen": "Goal: …\nOn screen: …"}     → {"answer": "The home page.\nclick 2", "sure": 0.99}
```

Anything that can answer like that will do. This version uses any server that speaks the OpenAI chat format, such as LM Studio or Ollama. Keep the prompts and examples in `brain.py`, make the top of the file this:

```python
import json, os, sys, urllib.request
out = os.fdopen(os.dup(1), "w"); os.dup2(2, 1)
URL, MODEL = "http://localhost:11434/v1/chat/completions", "your-model"
```

and replace everything from `path = sys.argv[1]` down with this:

```python
def ask(system, examples, said):
    turns = [{"role": "system", "content": system}]
    for a, b in examples: turns += [{"role": "user", "content": a}, {"role": "assistant", "content": b}]
    body = {"model": MODEL, "temperature": 0, "messages": turns + [{"role": "user", "content": said}]}
    r = urllib.request.Request(URL, json.dumps(body).encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(r, timeout=18))["choices"][0]["message"]["content"].strip()

apps = ", ".join(json.loads(sys.stdin.readline())["apps"])
for line in sys.stdin:
    q = json.loads(line)
    answer = ask(MOVES, SCREENS, q["screen"]) if "screen" in q else ask(PROMPT % apps, EXAMPLES, q["said"])
    print(json.dumps({"answer": answer, "sure": 1.0}), file=out, flush=True)
```

Then run `./build.sh` again. LARPdive still starts it with the Python in `~/Library/Application Support/MekaMode/model/.venv`, so make that too:

```sh
mkdir -p ~/"Library/Application Support/MekaMode/model"
cd ~/"Library/Application Support/MekaMode/model"
uv venv --python 3.12 .venv
```

You still need the Meka Commands mode in Superwhisper. `setup-voice.sh` adds it before it downloads anything, so you can stop it there with `⌃C`. Turn the model's thinking off if you can, because it has 20 seconds to answer.

A cloud model needs its own address and an API key header. **Then what you say, the names of your apps, and the text on your screen during multi-step tasks all get sent to that company.**

Prefer another dictation app? The Superwhisper parts are in `Sources/MekaMode/Actions.swift`, under `MARK: Superwhisper`.

</details>

## Make it yours

Nothing here is sacred. Keep the hand tracking, throw out the gestures, and wire in your own. The parts are separate on purpose:

```mermaid
flowchart LR
    C["📷 Camera"] --> H["Hand joints"] --> G["Gestures"] --> A["Actions"]
    G --> V["Voice + models"] --> A
```

| You want to | Look in |
|---|---|
| Change what a swipe does | `swipes` in `Sources/MekaMode/Actions.swift` |
| Change what a gesture does | `act` and `type` in `Sources/MekaMode/main.swift` |
| Recognize a new hand shape | `Features` in `Sources/MekaCore/Hand.swift` has the finger measurements, `Engine.swift` turns them into gestures |
| Draw new shapes, not just lines | `read` in `Sources/MekaCore/Stylus.swift` |
| Change how sensitive it is | `Tuning` in `Sources/MekaCore/Engine.swift` |
| Add a voice command | `Action` in `Sources/MekaCore/Commands.swift`, the prompt in `brain.py`, and `run` or `perform` in `Sources/MekaMode/Commander.swift` |
| Change what 👎 does | `never` in `Sources/MekaMode/main.swift` |
| Make the robot lady meaner | `remarks` in `Sources/MekaMode/Larp.swift` |

For example, to make swipe ↑ copy instead of undo, change its entry in `swipes` to:

```swift
.up: ("⌘C Copied", kVK_ANSI_C, .maskCommand)
```

Run `swift test` to check the gesture and command logic, then `./build.sh`.

Not built yet: a finger pistol, a scissor snip, and drawing a shape to run a specific command.

If you see a way to make it better, fork it. If you want to set it up for your grandma, do that. It's [MIT](LICENSE), so do what you want.

## The fine print

- **It really clicks things, and it can click the wrong thing.** Buttons that look like Buy or Delete need a second click, and voice tasks also ask before things like Send. It goes by the button's name, so it can miss one. Don't try this out in your bank.
- **Your camera stays private.** Pictures are never saved or sent. The positions of your hand joints *are* saved, in `~/Library/Logs/MekaMode`, so gestures can be tuned. Delete them whenever you like.
- **LARP mode shows the names of apps you have running.** Check before you film it.
- **It's signed by name only**, so macOS keeps your permissions when you rebuild. Another app could borrow that name to get the same permissions. If you keep it installed, put your own certificate in `build.sh`.
- **No warranty, no support, no promises.** It works on my machine, some of the time.
- Not affiliated with OpenAI, Superwhisper, Instagram, Marvel, or any actual skydiving.

`design.html` is the original plan. Most of it changed.
