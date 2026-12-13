// Test data only: the 12 /status answers evac_sim.py gives in its built-in scenes,
// used by the pretend ESP32 in tests. The app itself never uses these.

const String sampleScenesJson = r'''[
 {
  "haz": false,
  "quake": false,
  "span": {},
  "closed": [],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "NORTH",
  "scene": "All clear",
  "leds": "............................................................................",
  "temps": {},
  "cm": {}
 },
 {
  "haz": true,
  "quake": true,
  "span": {},
  "closed": [],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "NORTH",
  "scene": "Earthquake only (MPU)",
  "leds": "GGGGGGGGGG........GGGGGGGGGG........GGGGGGGGGG........GGGGGGGGGG........GG..",
  "temps": {},
  "cm": {}
 },
 {
  "haz": true,
  "quake": true,
  "span": {
   "upper": [
    20,
    28,
    "V8 + V9"
   ]
  },
  "closed": [],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "NORTH",
  "scene": "Earthquake + object in the upper hall: V8 sees 20 cm, V9 sees 32 cm",
  "leds": "GGGGGGGBBB........GGGGGGGGGGBBB.....GGGGGGGGGG........GGGGGGGGGG........GG..",
  "temps": {},
  "cm": {
   "V8": 20,
   "V9": 32
  }
 },
 {
  "haz": true,
  "quake": false,
  "span": {
   "upper": [
    8,
    14,
    "V8 + V9"
   ]
  },
  "closed": [],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "NORTH",
  "scene": "Object near the west end of the upper hall: V8 8 cm, V9 46 cm",
  "leds": "GGGBB.............GGGGGGGGGGGGGGGBB.GGGGGGGGGG........GGGGGGGGGG........GG..",
  "temps": {},
  "cm": {
   "V8": 8,
   "V9": 46
  }
 },
 {
  "haz": true,
  "quake": false,
  "span": {
   "upper": [
    27,
    33,
    "V8 + V9"
   ]
  },
  "closed": [],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "SOUTH",
  "scene": "Object on the lobby door, upper hall: V8 27 cm, V9 27 cm",
  "leds": "GGGGGGGGGBB.......GGGGGGGGGBB.......GGGGGGGGGG........GGGGGGGGGG........BBGG",
  "temps": {},
  "cm": {
   "V8": 27,
   "V9": 27
  }
 },
 {
  "haz": true,
  "quake": false,
  "span": {
   "lower": [
    44,
    54,
    "V10 + V11"
   ]
  },
  "closed": [],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "NORTH",
  "scene": "Object near the east end of the lower hall: V10 44 cm, V11 6 cm",
  "leds": "GGGGGGGGGG........GGGGGGGGGG........GGGGGGGGGGGGGGBBB.BGGBBB............GG..",
  "temps": {},
  "cm": {
   "V10": 44,
   "V11": 6
  }
 },
 {
  "haz": true,
  "quake": true,
  "span": {},
  "closed": [
   "E4"
  ],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "NORTH",
  "scene": "Earthquake + E4 exit blocked (MPU + V4)",
  "leds": "GGGGGGGGGG........GGGGGGGGGG........GGGGGGGGGGGGGGGGGG..................GG..",
  "temps": {},
  "cm": {}
 },
 {
  "haz": true,
  "quake": false,
  "span": {},
  "closed": [
   "E1"
  ],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "NORTH",
  "scene": "E1 exit blocked (V1)",
  "leds": "..................GGGGGGGGGGGGGGGGGGGGGGGGGGGG........GGGGGGGGGG........GG..",
  "temps": {},
  "cm": {}
 },
 {
  "haz": true,
  "quake": false,
  "span": {},
  "closed": [],
  "smoke": [],
  "fire": [],
  "lobby_blocked": true,
  "lobby": "OFF",
  "scene": "Lobby blocked (V5)",
  "leds": "GGGGGGGGGG........GGGGGGGGGG........GGGGGGGGGG........GGGGGGGGGG............",
  "temps": {},
  "cm": {}
 },
 {
  "haz": true,
  "quake": false,
  "span": {},
  "closed": [],
  "smoke": [
   "lower"
  ],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "NORTH",
  "scene": "Smoke in the lower hallway (MQ2)",
  "leds": "GGGGGGGGGG........GGGGGGGGGG........GGGGGG....GGGG....GGGGGG....GGGG....GG..",
  "temps": {},
  "cm": {}
 },
 {
  "haz": true,
  "quake": false,
  "span": {},
  "closed": [
   "E2"
  ],
  "smoke": [],
  "fire": [
   "upper"
  ],
  "lobby_blocked": false,
  "lobby": "SOUTH",
  "scene": "Fire upper hallway + E2 exit blocked (T1 + V2)",
  "leds": "GGGGGG....GGGG....GGGGGG....GGGG......................GGGGGGGGGGGGGGGGGG..GG",
  "temps": {},
  "cm": {}
 },
 {
  "haz": true,
  "quake": false,
  "span": {
   "upper": [
    25,
    35,
    "V8 + V9"
   ],
   "lower": [
    25,
    35,
    "V10 + V11"
   ]
  },
  "closed": [],
  "smoke": [],
  "fire": [],
  "lobby_blocked": false,
  "lobby": "TRAP",
  "scene": "Both doors cut: upper object 25-35 cm + lower object 25-35 cm",
  "leds": "GGGGGGGGBBBB......GGGGGGGGBBBB......GGGGGGGGBBBB......GGGGGGGGBBBB......BBBB",
  "temps": {},
  "cm": {
   "V8": 25,
   "V9": 25,
   "V10": 25,
   "V11": 25
  }
 }
]''';
