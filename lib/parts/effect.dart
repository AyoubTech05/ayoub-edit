part of '../tools.dart';

/* ------------------------------------------------------------------ */
/* AI Effect: a look for the user's own photo. The colours of each      */
/* effect come from the palette of its sample picture in the supplied   */
/* list. Everything runs on the phone, nothing is uploaded.             */
/* ------------------------------------------------------------------ */

// ---- generated from the thumbnail palettes of the supplied lists (see per-control log) ----
// [shadowR,G,B, highlightR,G,B, saturation, contrast, fade, warmth, vignette, glow, targetBrightness]
const Map<String, List<double>> _kEffectGrades = <String, List<double>>{
  "Sunlit": <double>[0.044, -0.002, -0.112, 0.04, -0.005, -0.07, 0.884, 0.98, 0.07, 0.071, 0.08, 0.25, 0.592],
  "Aquarium": <double>[-0.111, 0.027, 0.062, -0.023, 0.009, -0.019, 1.046, 0.98, 0.056, -0.076, 0.08, 0.0, 0.45],
  "Childlike": <double>[0.015, -0.005, 0.009, 0.028, -0.002, -0.065, 0.8, 0.98, 0.07, 0.05, 0.08, 0.0, 0.62],
  "Sunbay": <double>[0.017, -0.006, 0.011, -0.115, 0.029, 0.053, 0.90, 1.05, 0.07, -0.1, 0.08, 0.08, 0.42],
  "Bridal": <double>[-0.005, 0.005, -0.037, 0.021, -0.001, -0.054, 0.8, 1.008, 0.069, 0.023, 0.08, 0.3, 0.582],
  "Pixel Art": <double>[0.106, -0.038, 0.065, 0.09, -0.029, 0.021, 0.913, 0.996, 0.024, 0.035, 0.08, 0.0, 0.62],
  "Halo": <double>[0.093, -0.019, -0.088, 0.052, -0.003, -0.119, 1.4, 0.98, 0.012, 0.12, 0.35, 0.0, 0.311],
  "Dreamy": <double>[0.024, -0.009, 0.013, 0.12, -0.032, -0.038, 0.855, 0.981, 0.019, 0.024, 0.08, 0.35, 0.418],
  "Breeze": <double>[-0.068, 0.015, 0.048, -0.044, 0.014, -0.006, 0.875, 0.98, 0.063, -0.053, 0.08, 0.1, 0.597],
  "Sunlight": <double>[0.083, -0.016, -0.082, 0.061, -0.007, -0.115, 0.965, 0.98, 0.049, 0.095, 0.08, 0.0, 0.589],
  "Ethereal": <double>[0.115, -0.03, -0.042, 0.106, -0.024, -0.071, 1.02, 0.98, 0.07, 0.12, 0.08, 0.4, 0.591],
  "Sunset": <double>[0.025, -0.009, 0.015, 0.096, -0.02, -0.086, 0.964, 0.98, 0.033, 0.119, 0.12, 0.0, 0.386],
  "SolDay": <double>[0.1, -0.027, -0.023, 0.08, -0.013, -0.102, 1.209, 0.98, 0.034, 0.12, 0.08, 0.0, 0.456],
  "Fleura": <double>[0.0, 0.006, -0.061, -0.04, 0.012, -0.001, 0.8, 0.98, 0.07, 0.023, 0.08, 0.06, 0.62],
  "Citrus": <double>[0.069, -0.009, -0.11, 0.068, -0.009, -0.11, 1.097, 0.98, 0.07, 0.12, 0.08, 0.0, 0.574],
  "Sun Caf\u00e9": <double>[0.099, -0.021, -0.081, 0.06, -0.006, -0.115, 1.065, 0.995, 0.044, 0.09, 0.08, 0.0, 0.452],
  "Anime": <double>[-0.021, 0.004, 0.026, 0.034, -0.006, -0.04, 0.839, 1.03, 0.046, 0.028, 0.08, 0.0, 0.477],
  "Cartoon": <double>[0.024, -0.005, -0.023, 0.035, -0.005, -0.049, 0.8, 0.989, 0.07, 0.053, 0.08, 0.0, 0.62],
  "Pencil": <double>[0.004, -0.014, 0.129, -0.005, 0.012, -0.104, 0.929, 0.98, 0.07, 0.026, 0.08, 0.0, 0.62],
  "Sticker": <double>[0.008, -0.004, 0.016, 0.009, -0.003, -0.001, 0.8, 0.984, 0.052, 0.007, 0.08, 0.0, 0.62],
  "Tower": <double>[0.013, -0.0, -0.034, 0.03, 0.004, -0.126, 1.29, 0.98, 0.003, 0.104, 0.35, 0.0, 0.3],
  "Moon": <double>[-0.049, 0.005, 0.1, 0.002, 0.0, -0.008, 1.091, 0.98, 0.014, -0.011, 0.25, 0.15, 0.3],
  "Bar Chic": <double>[0.05, -0.009, -0.056, 0.078, -0.013, -0.103, 1.161, 0.98, 0.015, 0.1, 0.3, 0.0, 0.3],
  "Nighty": <double>[0.016, 0.001, -0.056, 0.037, -0.004, -0.066, 0.847, 0.98, 0.034, 0.034, 0.18, 0.0, 0.372],
  "Snowy": <double>[0.081, -0.026, 0.022, -0.046, 0.004, 0.099, 0.8, 0.98, 0.049, -0.035, 0.1, 0.0, 0.535],
  "Sunbeam": <double>[0.042, -0.0, -0.123, 0.054, -0.004, -0.118, 1.127, 0.987, 0.07, 0.101, 0.08, 0.25, 0.455],
  "Maple": <double>[0.056, -0.009, -0.075, 0.069, -0.009, -0.11, 1.17, 0.98, 0.028, 0.12, 0.08, 0.0, 0.444],
  "Hydrangea": <double>[-0.038, 0.015, -0.037, -0.028, 0.009, -0.011, 1.009, 0.987, 0.021, -0.014, 0.08, 0.0, 0.414],
  "Bougain": <double>[0.102, -0.025, -0.048, 0.049, -0.002, -0.12, 1.244, 0.984, 0.022, 0.12, 0.08, 0.0, 0.499],
  "Lakeside": <double>[0.008, 0.002, -0.045, -0.032, 0.009, 0.003, 0.8, 0.98, 0.055, 0.022, 0.08, 0.2, 0.58],
  "Hillray": <double>[0.049, -0.008, -0.065, 0.057, -0.007, -0.095, 0.974, 1.024, 0.034, 0.083, 0.15, 0.0, 0.432],
  "Fairy": <double>[0.121, -0.033, -0.033, 0.079, -0.013, -0.103, 1.278, 0.98, 0.04, 0.12, 0.2, 0.3, 0.356],
  "Sakura": <double>[-0.006, -0.0, 0.021, 0.04, -0.009, -0.033, 0.8, 0.986, 0.034, 0.031, 0.08, 0.3, 0.62],
};

const Map<String, List<double>> _kAnimeGrades = <String, List<double>>{
  "Anime: Christmas Hold Gift": <double>[0.022, -0.01, 0.039, 0.052, -0.01, -0.05, 0.938, 0.994, 0.034, 0.001, 0.0, 0.1, 0.375],
  "Anime: Christmas Village": <double>[0.118, -0.035, -0.004, 0.071, -0.014, -0.07, 1.017, 1.005, 0.023, 0.031, 0.0, 0.1, 0.362],
  "Anime: Christmas Snowman": <double>[0.124, -0.036, -0.011, -0.039, 0.006, 0.06, 0.953, 1.051, 0.039, -0.049, 0.0, 0.1, 0.59],
  "Anime: Santa Claus": <double>[0.082, -0.023, -0.019, 0.048, -0.011, -0.033, 0.967, 0.98, 0.037, 0.042, 0.0, 0.1, 0.322],
  "Illustration: Lovely Reindeer": <double>[0.01, 0.001, -0.038, 0.074, -0.013, -0.085, 0.915, 0.98, 0.07, 0.073, 0.0, 0.1, 0.352],
  "Cartoon: Christmas Cozy Room": <double>[0.084, -0.021, -0.042, 0.082, -0.014, -0.1, 1.107, 0.98, 0.026, 0.085, 0.0, 0.1, 0.35],
  "Cartoon: Christmas Crystal Ball": <double>[0.043, -0.012, -0.01, 0.089, -0.018, -0.088, 0.806, 0.982, 0.048, 0.05, 0.0, 0.1, 0.388],
  "Anime: Holy Night": <double>[-0.006, 0.001, 0.011, 0.046, -0.008, -0.052, 0.8, 0.98, 0.058, 0.023, 0.0, 0.1, 0.454],
  "Anime: New Year Firework": <double>[0.017, -0.008, 0.031, 0.094, -0.022, -0.058, 0.949, 0.98, 0.05, 0.043, 0.0, 0.1, 0.343],
  "Anime: Jack O'Lantern Witch": <double>[0.069, -0.018, -0.03, 0.086, -0.016, -0.096, 1.056, 0.985, 0.013, 0.12, 0.0, 0.1, 0.305],
  "Anime: Bone Witch": <double>[0.03, -0.007, -0.014, 0.092, -0.018, -0.09, 0.862, 0.98, 0.012, 0.075, 0.0, 0.1, 0.3],
  "Illustration: Halloween Adventure": <double>[0.035, -0.014, 0.035, 0.096, -0.02, -0.085, 0.913, 1.041, 0.034, 0.092, 0.0, 0.1, 0.481],
  "Anime: Horrorween": <double>[0.0, -0.006, 0.055, -0.103, 0.033, -0.026, 1.064, 0.98, 0.014, -0.048, 0.0, 0.1, 0.3],
  "Fiction: Witchcraft": <double>[-0.025, 0.001, 0.061, 0.019, -0.008, 0.024, 0.928, 0.98, 0.024, -0.052, 0.0, 0.1, 0.3],
  "Toy: American Hero": <double>[0.055, -0.018, 0.011, 0.07, -0.019, -0.019, 0.8, 0.98, 0.07, 0.029, 0.0, 0.1, 0.593],
  "Toy: Iron Suit": <double>[0.107, -0.029, -0.028, 0.022, -0.005, -0.013, 0.8, 0.98, 0.028, 0.022, 0.0, 0.1, 0.58],
  "Toy: Spider Hero": <double>[0.08, -0.021, -0.03, 0.033, -0.007, -0.024, 0.8, 0.998, 0.033, 0.039, 0.0, 0.1, 0.54],
  "Art: Mid-Autumn Moon Lady": <double>[-0.011, 0.0, 0.029, -0.001, 0.001, -0.007, 0.8, 0.999, 0.057, -0.019, 0.0, 0.1, 0.62],
  "Art: Mid-Autumn Moon Boy": <double>[0.02, -0.004, -0.016, 0.02, 0.001, -0.067, 0.934, 0.98, 0.029, 0.04, 0.0, 0.1, 0.3],
  "Art: Mid-Autumn Halter Top": <double>[-0.004, 0.005, -0.041, 0.029, 0.002, -0.102, 0.985, 0.996, 0.046, 0.038, 0.0, 0.1, 0.42],
  "Cartoon: Moon Tale": <double>[0.041, -0.008, -0.043, 0.017, -0.006, 0.011, 0.865, 1.034, 0.037, 0.027, 0.0, 0.1, 0.487],
  "Anime: Moon Tale": <double>[0.03, -0.011, 0.02, 0.022, -0.006, -0.005, 0.8, 1.022, 0.051, 0.008, 0.0, 0.1, 0.561],
  "Cartoon: Moon Cake": <double>[0.029, -0.011, 0.028, 0.076, -0.012, -0.105, 1.137, 1.032, 0.014, 0.083, 0.0, 0.1, 0.398],
  "Anime: Lion Dance": <double>[0.039, -0.014, 0.029, 0.08, -0.017, -0.07, 0.914, 1.011, 0.041, 0.044, 0.0, 0.1, 0.483],
  "Anime: Star Lantern": <double>[0.006, -0.006, 0.045, 0.087, -0.017, -0.084, 0.967, 1.047, 0.013, 0.043, 0.0, 0.1, 0.465],
  "Anime: Vietnam Stamp": <double>[0.05, -0.016, 0.01, -0.03, 0.013, -0.037, 0.915, 0.98, 0.07, 0.041, 0.0, 0.1, 0.585],
  "Anime: National Day": <double>[0.111, -0.027, -0.062, -0.051, 0.013, 0.018, 0.983, 0.981, 0.063, 0.029, 0.0, 0.1, 0.584],
  "Cartoon: National Day": <double>[0.054, -0.008, -0.077, 0.049, -0.002, -0.12, 1.05, 0.988, 0.036, 0.1, 0.0, 0.1, 0.496],
  "Anime: Vietnam Liberation Parade": <double>[0.122, -0.034, -0.028, 0.004, -0.001, -0.004, 0.863, 0.989, 0.067, 0.006, 0.0, 0.1, 0.581],
  "Anime: Vietnam Soldier Avatar": <double>[0.057, -0.011, -0.061, -0.059, 0.019, -0.015, 0.895, 1.008, 0.053, 0.009, 0.0, 0.1, 0.574],
  "Anime: Vietnam Chibi Soldier": <double>[0.025, -0.003, -0.038, -0.043, 0.018, -0.054, 0.836, 1.016, 0.066, 0.034, 0.0, 0.1, 0.557],
  "Anime: Vietnam Chibi Navy": <double>[0.026, -0.014, 0.062, -0.046, 0.012, 0.015, 0.936, 0.985, 0.07, -0.07, 0.0, 0.1, 0.605],
  "Anime: Songkran": <double>[0.078, -0.022, -0.01, 0.086, -0.016, -0.096, 0.926, 0.993, 0.046, 0.078, 0.0, 0.1, 0.458],
  "Cartoon: Water Gun": <double>[0.047, -0.013, -0.008, 0.098, -0.021, -0.083, 0.865, 0.98, 0.07, 0.057, 0.0, 0.1, 0.465],
  "Anime: Songkran Elephant": <double>[0.047, -0.013, -0.006, 0.038, -0.005, -0.065, 0.828, 1.022, 0.04, 0.046, 0.0, 0.1, 0.483],
  "Illustration: New Snake Year": <double>[0.123, -0.034, -0.025, 0.014, 0.002, -0.058, 0.967, 1.018, 0.07, 0.043, 0.0, 0.1, 0.62],
  "Anime: Modern Flower Market": <double>[0.123, -0.034, -0.025, 0.047, -0.011, -0.031, 1.007, 1.029, 0.037, 0.112, 0.0, 0.1, 0.486],
  "Anime: Traditional Flower Market": <double>[0.113, -0.028, -0.058, 0.059, -0.012, -0.057, 0.928, 0.983, 0.058, 0.091, 0.0, 0.1, 0.525],
  "Anime: To Dragon Gate": <double>[0.1, -0.03, 0.006, 0.011, 0.004, -0.071, 0.916, 0.98, 0.064, 0.028, 0.0, 0.1, 0.613],
  "Anime 1980s": <double>[-0.006, -0.0, 0.019, -0.002, 0.001, -0.001, 0.8, 0.982, 0.052, -0.001, 0.0, 0.1, 0.54],
  "General: Crescent Moon": <double>[0.004, -0.005, 0.035, 0.071, -0.017, -0.041, 0.8, 1.01, 0.061, 0.038, 0.0, 0.1, 0.605],
  "Illustration: Study": <double>[-0.04, -0.001, 0.124, -0.011, -0.003, 0.059, 1.042, 1.021, 0.07, -0.1, 0.0, 0.1, 0.62],
  "Illustration: Work": <double>[-0.024, -0.004, 0.115, 0.015, -0.004, -0.006, 0.981, 1.065, 0.046, -0.006, 0.0, 0.1, 0.62],
  "General: Underwater": <double>[0.006, -0.006, 0.039, 0.034, -0.011, 0.006, 0.8, 0.98, 0.06, -0.006, 0.0, 0.1, 0.436],
  "Special Effect: Shine Light": <double>[0.011, -0.006, 0.032, 0.046, -0.009, -0.042, 0.86, 0.998, 0.027, 0.031, 0.0, 0.1, 0.544],
  "Illustration: Guitarist": <double>[-0.02, 0.0, 0.054, 0.043, -0.008, -0.044, 0.947, 1.087, 0.041, 0.055, 0.0, 0.1, 0.557],
  "Illustration: Petfie": <double>[0.073, -0.026, 0.043, 0.044, -0.011, -0.017, 0.8, 0.987, 0.07, 0.065, 0.0, 0.1, 0.62],
  "Cartoon: Magic Kid": <double>[0.02, -0.013, 0.069, 0.053, -0.027, 0.115, 0.914, 0.98, 0.024, -0.043, 0.0, 0.1, 0.312],
  "Toy: Cute Mecha": <double>[0.019, -0.004, -0.017, 0.066, -0.008, -0.112, 0.851, 1.02, 0.018, 0.063, 0.0, 0.1, 0.316],
  "Cartoon: Lantern Festival": <double>[0.089, -0.023, -0.03, 0.108, -0.025, -0.067, 0.962, 0.985, 0.04, 0.1, 0.0, 0.1, 0.432],
  "Anime: Dragon Adventure": <double>[0.121, -0.032, -0.036, 0.07, -0.014, -0.071, 0.869, 0.98, 0.07, 0.081, 0.0, 0.1, 0.62],
  "Cartoon: Kids New Year": <double>[0.08, -0.024, -0.003, 0.097, -0.02, -0.084, 0.996, 0.98, 0.058, 0.114, 0.0, 0.1, 0.369],
  "Cartoon: Flower Market": <double>[0.11, -0.026, -0.063, 0.078, -0.013, -0.103, 1.037, 0.99, 0.07, 0.12, 0.0, 0.1, 0.563],
  "Valentine: Cupid Angel": <double>[0.123, -0.034, -0.024, 0.072, -0.021, -0.004, 0.8, 0.98, 0.07, 0.047, 0.0, 0.1, 0.62],
  "Valentine: RoboHeart": <double>[0.092, -0.03, 0.03, 0.046, -0.013, -0.003, 0.8, 0.98, 0.07, 0.035, 0.0, 0.1, 0.62],
  "Cartoon: Kids in Forest": <double>[0.027, -0.006, -0.016, 0.02, 0.0, -0.061, 0.8, 0.98, 0.07, 0.027, 0.0, 0.1, 0.49],
  "Cartoon: Kids in Desert": <double>[0.071, -0.017, -0.043, 0.079, -0.013, -0.103, 0.917, 0.98, 0.07, 0.092, 0.0, 0.1, 0.573],
  "General: Enchanting": <double>[0.026, -0.02, 0.126, 0.008, -0.006, 0.038, 0.819, 1.007, 0.07, -0.044, 0.0, 0.1, 0.62],
  "Special Effect: Night Butterfly": <double>[0.049, -0.026, 0.117, 0.087, -0.035, 0.09, 1.083, 0.982, 0.017, -0.02, 0.0, 0.1, 0.3],
  "Special Effect: Aurora Fox": <double>[0.025, -0.006, -0.01, 0.088, -0.017, -0.094, 0.861, 0.98, 0.032, 0.049, 0.0, 0.1, 0.347],
  "Anime: Folktale": <double>[0.06, -0.012, -0.055, 0.06, -0.007, -0.103, 0.899, 0.99, 0.07, 0.072, 0.0, 0.1, 0.62],
  "Anime: Retro": <double>[-0.007, 0.003, -0.007, 0.023, 0.0, -0.069, 0.822, 0.983, 0.035, 0.021, 0.0, 0.1, 0.387],
  "Anime: Attractive": <double>[0.048, -0.013, -0.016, -0.018, 0.008, -0.031, 0.8, 1.031, 0.05, 0.021, 0.0, 0.1, 0.586],
  "Anime: Chibi": <double>[0.005, -0.004, 0.023, 0.032, -0.007, -0.028, 0.8, 0.981, 0.022, 0.007, 0.0, 0.1, 0.508],
  "Vintage Western": <double>[0.042, -0.007, -0.06, 0.035, -0.001, -0.095, 0.849, 0.98, 0.07, 0.091, 0.0, 0.1, 0.62],
  "Circular": <double>[0.08, -0.02, -0.041, 0.073, -0.011, -0.107, 1.01, 1.03, 0.038, 0.12, 0.0, 0.1, 0.567],
  "Polygon": <double>[-0.053, 0.004, 0.118, 0.038, 0.001, -0.119, 0.91, 0.98, 0.07, 0.057, 0.0, 0.1, 0.62],
  "Coutryside": <double>[-0.02, 0.006, 0.004, 0.042, -0.006, -0.069, 0.894, 0.995, 0.017, 0.017, 0.0, 0.1, 0.53],
  "Painting: Ink": <double>[0.072, -0.02, -0.015, 0.084, -0.016, -0.087, 0.906, 1.037, 0.033, 0.11, 0.0, 0.1, 0.458],
  "Painting: Night": <double>[0.008, -0.001, -0.009, 0.069, -0.01, -0.109, 0.924, 0.98, 0.018, 0.058, 0.0, 0.1, 0.3],
  "Special Effect: Explosion": <double>[0.049, -0.012, -0.024, 0.071, -0.01, -0.108, 0.919, 0.98, 0.03, 0.089, 0.0, 0.1, 0.308],
  "Special Effect: Fire": <double>[0.06, -0.014, -0.036, 0.082, -0.014, -0.1, 0.967, 0.98, 0.036, 0.101, 0.0, 0.1, 0.349],
  "General: Village Nightfall": <double>[0.001, 0.002, -0.02, 0.077, -0.012, -0.104, 0.817, 0.98, 0.068, 0.046, 0.0, 0.1, 0.479],
  "Old Newspaper": <double>[0.006, 0.002, -0.037, 0.075, -0.012, -0.105, 0.898, 0.98, 0.027, 0.067, 0.0, 0.1, 0.36],
  "Painting: Watercolor": <double>[0.031, -0.009, -0.007, 0.022, -0.005, -0.015, 0.8, 1.015, 0.061, 0.03, 0.0, 0.1, 0.62],
  "Painting: Nature": <double>[0.02, -0.004, -0.022, 0.021, -0.004, -0.023, 0.8, 0.98, 0.037, 0.029, 0.0, 0.1, 0.346],
  "Fiction: Mecha": <double>[0.018, -0.005, -0.009, 0.029, -0.006, -0.027, 0.8, 0.98, 0.033, 0.026, 0.0, 0.1, 0.333],
  "Special Effect: Jellyfish": <double>[0.056, -0.014, -0.027, 0.091, -0.018, -0.091, 0.953, 0.98, 0.045, 0.096, 0.0, 0.1, 0.4],
  "Art: Chinese Ancient": <double>[0.029, -0.005, -0.034, 0.061, -0.009, -0.09, 0.8, 0.98, 0.067, 0.05, 0.0, 0.1, 0.466],
  "Fiction: Fairy": <double>[0.062, -0.017, -0.015, 0.11, -0.026, -0.064, 0.915, 0.984, 0.061, 0.063, 0.0, 0.1, 0.472],
  "Painting: Impasto": <double>[-0.023, 0.007, 0.003, 0.032, -0.001, -0.08, 0.863, 0.98, 0.022, 0.014, 0.0, 0.1, 0.311],
  "Art: Vibrant": <double>[0.069, -0.017, -0.039, 0.09, -0.018, -0.092, 1.074, 0.98, 0.043, 0.12, 0.0, 0.1, 0.328],
  "Special Effect: Neon Light": <double>[0.014, -0.011, 0.062, 0.036, -0.01, -0.005, 1.105, 1.002, 0.011, -0.0, 0.0, 0.1, 0.3],
  "Fiction: Celestia": <double>[0.008, -0.001, -0.008, -0.015, 0.003, 0.01, 0.8, 0.98, 0.07, -0.004, 0.0, 0.1, 0.548],
  "Anime: Plain": <double>[0.05, -0.01, -0.049, 0.083, -0.015, -0.099, 0.916, 0.99, 0.031, 0.082, 0.0, 0.1, 0.511],
  "Movie: Star Wars": <double>[0.019, -0.004, -0.022, 0.073, -0.012, -0.099, 0.85, 0.998, 0.027, 0.055, 0.0, 0.1, 0.429],
  "Fiction: Space Demon": <double>[0.043, -0.013, 0.004, 0.104, -0.023, -0.075, 0.904, 0.98, 0.027, 0.054, 0.0, 0.1, 0.3],
  "Fiction: Heavenly Entity": <double>[-0.01, 0.002, 0.013, 0.057, -0.009, -0.076, 0.8, 0.98, 0.041, 0.021, 0.0, 0.1, 0.382],
  "Anime: Elegance": <double>[0.045, -0.009, -0.045, 0.057, -0.009, -0.079, 0.936, 1.01, 0.029, 0.067, 0.0, 0.1, 0.402],
  "Movie: Death Squad": <double>[0.037, -0.007, -0.038, 0.06, -0.008, -0.092, 0.867, 0.98, 0.028, 0.05, 0.0, 0.1, 0.362],
  "Fiction: Elf": <double>[0.041, -0.01, -0.023, 0.088, -0.017, -0.094, 0.893, 0.98, 0.024, 0.064, 0.0, 0.1, 0.3],
  "Art: Chinese": <double>[0.063, -0.016, -0.03, 0.054, -0.011, -0.051, 0.8, 0.98, 0.066, 0.059, 0.0, 0.1, 0.509],
  "Anime: Comic": <double>[-0.0, -0.003, 0.03, 0.033, -0.009, -0.009, 0.873, 0.983, 0.037, 0.006, 0.0, 0.1, 0.439],
  "New Dragon Year": <double>[0.112, -0.027, -0.06, 0.072, -0.012, -0.09, 0.954, 0.982, 0.047, 0.098, 0.0, 0.1, 0.562],
  "Tet Flower Market": <double>[0.105, -0.026, -0.053, 0.068, -0.013, -0.075, 0.953, 0.993, 0.05, 0.085, 0.0, 0.1, 0.49],
  "Anime Simple": <double>[0.0, -0.002, 0.018, 0.01, -0.001, -0.024, 0.8, 0.995, 0.049, 0.035, 0.0, 0.1, 0.62],
  "Anime Cute": <double>[-0.003, -0.0, 0.011, 0.022, -0.005, -0.021, 0.8, 1.033, 0.039, 0.036, 0.0, 0.1, 0.551],
  "Cute Cartoon": <double>[0.057, -0.013, -0.036, 0.07, -0.01, -0.109, 0.964, 0.994, 0.048, 0.095, 0.0, 0.1, 0.498],
  "3D": <double>[0.033, -0.007, -0.024, 0.074, -0.014, -0.077, 0.906, 1.039, 0.02, 0.073, 0.0, 0.1, 0.316],
  "Artistry": <double>[-0.013, -0.0, 0.043, 0.048, -0.012, -0.022, 0.816, 1.029, 0.019, 0.027, 0.0, 0.1, 0.62],
  "Illustration": <double>[0.019, -0.013, 0.079, 0.031, -0.009, -0.006, 1.05, 1.047, 0.025, 0.12, 0.0, 0.1, 0.47],
  "Oil Painting": <double>[0.049, -0.009, -0.058, 0.058, -0.008, -0.097, 0.882, 0.987, 0.024, 0.035, 0.0, 0.1, 0.462],
  "Lego": <double>[0.013, -0.007, 0.029, -0.035, 0.009, 0.009, 0.823, 1.002, 0.037, -0.008, 0.0, 0.1, 0.58],
  "Cartoon": <double>[-0.034, 0.012, -0.014, -0.052, 0.012, 0.032, 0.829, 1.018, 0.054, -0.039, 0.0, 0.1, 0.501],
  "Whimsy": <double>[0.093, -0.022, -0.057, 0.079, -0.013, -0.102, 1.023, 1.056, 0.03, 0.113, 0.0, 0.1, 0.497],
  "Pixel Art": <double>[0.047, -0.014, 0.005, 0.001, 0.007, -0.074, 1.052, 1.087, 0.002, 0.05, 0.0, 0.1, 0.464],
  "Minecraft": <double>[0.049, -0.01, -0.043, 0.008, -0.001, -0.015, 0.8, 0.98, 0.04, 0.026, 0.0, 0.1, 0.59],
  "Musketeer": <double>[0.025, -0.006, -0.014, 0.037, -0.006, -0.048, 0.8, 1.009, 0.024, 0.034, 0.0, 0.1, 0.432],
};

const Map<String, String> _kAnimeCategory = <String, String>{
  "Anime: Christmas Hold Gift": "Anime",
  "Anime: Christmas Village": "Anime",
  "Anime: Christmas Snowman": "Anime",
  "Anime: Santa Claus": "Anime",
  "Illustration: Lovely Reindeer": "Illustration",
  "Cartoon: Christmas Cozy Room": "Cartoon",
  "Cartoon: Christmas Crystal Ball": "Cartoon",
  "Anime: Holy Night": "Anime",
  "Anime: New Year Firework": "Anime",
  "Anime: Jack O'Lantern Witch": "Anime",
  "Anime: Bone Witch": "Anime",
  "Illustration: Halloween Adventure": "Illustration",
  "Anime: Horrorween": "Anime",
  "Fiction: Witchcraft": "Fiction",
  "Toy: American Hero": "Toy Figurine",
  "Toy: Iron Suit": "Toy Figurine",
  "Toy: Spider Hero": "Toy Figurine",
  "Art: Mid-Autumn Moon Lady": "Art",
  "Art: Mid-Autumn Moon Boy": "Art",
  "Art: Mid-Autumn Halter Top": "Art",
  "Cartoon: Moon Tale": "Cartoon",
  "Anime: Moon Tale": "Anime",
  "Cartoon: Moon Cake": "Cartoon",
  "Anime: Lion Dance": "Anime",
  "Anime: Star Lantern": "Anime",
  "Anime: Vietnam Stamp": "Anime",
  "Anime: National Day": "Anime",
  "Cartoon: National Day": "Cartoon",
  "Anime: Vietnam Liberation Parade": "Anime",
  "Anime: Vietnam Soldier Avatar": "Anime",
  "Anime: Vietnam Chibi Soldier": "Anime",
  "Anime: Vietnam Chibi Navy": "Anime",
  "Anime: Songkran": "Anime",
  "Cartoon: Water Gun": "Cartoon",
  "Anime: Songkran Elephant": "Anime",
  "Illustration: New Snake Year": "Illustration",
  "Anime: Modern Flower Market": "Anime",
  "Anime: Traditional Flower Market": "Anime",
  "Anime: To Dragon Gate": "Anime",
  "Anime 1980s": "Anime",
  "General: Crescent Moon": "General",
  "Illustration: Study": "Illustration",
  "Illustration: Work": "Illustration",
  "General: Underwater": "General",
  "Special Effect: Shine Light": "Special Effect",
  "Illustration: Guitarist": "Illustration",
  "Illustration: Petfie": "Illustration",
  "Cartoon: Magic Kid": "Cartoon",
  "Toy: Cute Mecha": "Toy Figurine",
  "Cartoon: Lantern Festival": "Cartoon",
  "Anime: Dragon Adventure": "New Year's",
  "Cartoon: Kids New Year": "New Year's",
  "Cartoon: Flower Market": "New Year's",
  "Valentine: Cupid Angel": "Valentine",
  "Valentine: RoboHeart": "Valentine",
  "Cartoon: Kids in Forest": "Cartoon",
  "Cartoon: Kids in Desert": "Cartoon",
  "General: Enchanting": "General",
  "Special Effect: Night Butterfly": "Special Effect",
  "Special Effect: Aurora Fox": "Special Effect",
  "Anime: Folktale": "Anime",
  "Anime: Retro": "Anime",
  "Anime: Attractive": "Anime",
  "Anime: Chibi": "Anime",
  "Vintage Western": "Art",
  "Circular": "Art",
  "Polygon": "Art",
  "Coutryside": "General",
  "Painting: Ink": "Painting",
  "Painting: Night": "Painting",
  "Special Effect: Explosion": "Special Effect",
  "Special Effect: Fire": "Special Effect",
  "General: Village Nightfall": "General",
  "Old Newspaper": "General",
  "Painting: Watercolor": "Painting",
  "Painting: Nature": "Painting",
  "Fiction: Mecha": "Fiction",
  "Special Effect: Jellyfish": "Special Effect",
  "Art: Chinese Ancient": "Art",
  "Fiction: Fairy": "Fiction",
  "Painting: Impasto": "Painting",
  "Art: Vibrant": "Art",
  "Special Effect: Neon Light": "Special Effect",
  "Fiction: Celestia": "Fiction",
  "Anime: Plain": "Anime",
  "Movie: Star Wars": "Movie",
  "Fiction: Space Demon": "Fiction",
  "Fiction: Heavenly Entity": "Fiction",
  "Anime: Elegance": "Anime",
  "Movie: Death Squad": "Movie",
  "Fiction: Elf": "Fiction",
  "Art: Chinese": "Art",
  "Anime: Comic": "Anime",
  "New Dragon Year": "General",
  "Tet Flower Market": "General",
  "Anime Simple": "Anime",
  "Anime Cute": "Anime",
  "Cute Cartoon": "Cartoon",
  "3D": "General",
  "Artistry": "Art",
  "Illustration": "Art",
  "Oil Painting": "Art",
  "Lego": "Special Effect",
  "Cartoon": "Cartoon",
  "Whimsy": "Art",
  "Pixel Art": "Art",
  "Minecraft": "Special Effect",
  "Musketeer": "Clothes",
};

/// Effects whose sample picture is a drawing: they use a drawing pass instead of a grade.
/// Colour looks that came out within 10 of 255 of another look on the same photos (mean difference), so they are not offered.
const Set<String> effectGradesDropped = <String>{
  'Aquarium', 'Bar Chic', 'Breeze', 'Bridal', 'Halo', 'Hillray', 'Hydrangea', 'Lakeside', 'Maple',
  'Sakura', 'SolDay', 'Sun Caf\u00e9', 'Sunbeam', 'Sunlight', 'Sunlit', 'Sunset',
  'Nighty', 'Moon', 'Citrus', 'Ethereal', 'Sticker',
};

const Map<String, String> _kEffectFamily = <String, String>{
  'Childlike': 'childlike',
  'Pixel Art': 'pixel',
  'Anime': 'anime',
  'Cartoon': 'cartoon',
  'Pencil': 'pencil',
};

String _animeFamily(String category) {
  switch (category) {
    case 'Anime':
    case 'Fiction':
      return 'anime';
    case 'Cartoon':
      return 'cartoon';
    case 'Illustration':
      return 'illus';
    case 'Art':
    case 'Painting':
      return 'paint';
    case 'Toy Figurine':
      return 'toy';
    case 'Special Effect':
      return 'glow';
  }
  return 'soft';
}

/// Public access for measurement and tests: exactly the recipe an effect tile uses.
AiRaster Function(AiRaster) effectRecipeFor(String name, {bool anime = false}) =>
    _effectRecipe(name, anime: anime);

/// Grades that read too faint at full strength get their change scaled up a little.
const Map<String, double> _kGradeBoost = <String, double>{};

AiRaster _boosted(AiRaster o, AiRaster l, double k) {
  final AiRaster r = AiRaster(o.w, o.h);
  for (int i = 0; i < o.p.length; i++) {
    final double v = o.p[i] + (l.p[i] - o.p[i]) * k;
    r.p[i] = v < 0 ? 0 : (v > 1 ? 1 : v);
  }
  return r;
}

/// Effect tiles that run the real cartoon pass. kr, palette size, line strength, saturation.
const Map<String, List<double>> _kToonParams = <String, List<double>>{
  'Cartoon': <double>[0.009, 10, 1.00, 1.15],
  'Anime': <double>[0.008, 14, 0.90, 1.10],
  'Childlike': <double>[0.006, 6, 0.95, 1.45],
  'Sunbay': <double>[0.007, 12, 0.70, 1.20],
  'Dreamy': <double>[0.008, 14, 0.55, 1.05],
  'Fleura': <double>[0.007, 12, 0.65, 1.15],
  'Tower': <double>[0.007, 10, 0.85, 1.05],
  'Snowy': <double>[0.007, 9, 0.75, 0.85],
  'Bougain': <double>[0.007, 11, 0.80, 1.25],
  'Fairy': <double>[0.006, 13, 0.60, 1.15],
};

AiRaster Function(AiRaster) _effectRecipe(String name, {bool anime = false}) {
  // The same name can be one of the six drawn looks and an item of the anime set.
  // The screen that opened it says which one was tapped.
  if (anime && _kAnimeGrades.containsKey(name)) {
    final List<double> ag0 = _kAnimeGrades[name]!;
    final String f0 = _animeFamily(_kAnimeCategory[name] ?? '');
    return (AiRaster s) => aiGrade(aiStyle(f0, s), ag0, exposure: false, amount: 0.8);
  }
  // A tile is never a drawn pass here: every AI Effect tile is a colour grade, so a photo
  // cannot band into flat patches. The drawn families stay in AI Art, where drawing is the promise.
  final String? fam = _kEffectFamily[name];
  if (fam != null) return (AiRaster s) => aiStyle(fam, s);
  final List<double>? g = _kEffectGrades[name];
  if (g != null) {
    final double boost = _kGradeBoost[name] ?? 1.0;
    if (boost == 1.0) return (AiRaster s) => aiGrade(s, g);
    return (AiRaster s) => _boosted(s, aiGrade(s, g), boost);
  }
  final List<double>? ag = _kAnimeGrades[name];
  if (ag != null) {
    final String f = _animeFamily(_kAnimeCategory[name] ?? '');
    return (AiRaster s) => aiGrade(aiStyle(f, s), ag, exposure: false, amount: 0.8);
  }
  return (AiRaster s) => aiStyle('soft', s);
}

/// A look that is not offered. Lists hide these names, so this is only a safety net: it leaves the
/// screen at once and shows nothing.
class _GoneScreen extends StatefulWidget {
  const _GoneScreen();
  @override
  State<_GoneScreen> createState() => _GoneScreenState();
}

class _GoneScreenState extends State<_GoneScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// True when this look is offered (lists use it to hide the dropped ones).
bool effectOffered(String name) {
  final bool drawn = _kAnimeGrades.containsKey(name) || _kEffectFamily.containsKey(name);
  return (drawn || _kEffectGrades.containsKey(name)) && !effectGradesDropped.contains(name);
}

class EffectScreen extends StatelessWidget {
  final String name;
  final bool anime;
  const EffectScreen({super.key, required this.name, this.anime = false});

  @override
  Widget build(BuildContext context) {
    final bool drawn = _kAnimeGrades.containsKey(name) || _kEffectFamily.containsKey(name);
    final bool known = (drawn || _kEffectGrades.containsKey(name)) && !effectGradesDropped.contains(name);
    if (!known) return const _GoneScreen();
    return LookScreen(
      title: name,
      subtitle: drawn
          ? 'An approximate style'
          : 'Colours matched to a sample',
      recipe: _effectRecipe(name, anime: anime),
      maxLongEdge: drawn ? 1800 : 2400,
      defaultStrength: name == 'Sunbay' ? 0.85 : 1.0,
      minStrength: name == 'Sunbay' ? 0.7 : 0.0,
      maxStrength: name == 'Sunbay' ? 0.85 : 1.0,
    );
  }
}

/* ------------------------------------------------------------------ */
/* Shared screen for AI Effect and AI Art                              */
/* ------------------------------------------------------------------ */

class LookScreen extends StatefulWidget {
  final String title;
  final String? subtitle;
  final AiRaster Function(AiRaster) recipe;
  final int maxLongEdge;
  final double defaultStrength;
  /// Lowest strength that still looks right for this look (a half-way mix of warm and cool goes grey-green).
  final double minStrength;
  final double maxStrength;
  /// Shown when a stray back would throw the look away.
  final String what;
  const LookScreen({
    super.key,
    required this.title,
    required this.recipe,
    this.subtitle,
    this.maxLongEdge = 2400,
    this.defaultStrength = 0.8,
    this.minStrength = 0.0,
    this.maxStrength = 1.0,
    this.what = 'This look will be lost.',
  });

  @override
  State<LookScreen> createState() => _LookScreenState();
}

class _LookScreenState extends State<LookScreen> with Undoable<LookScreen> {
  final GlobalKey _shot = GlobalKey();
  PhotoRef _photo = const PhotoRef.empty();
  PhotoRef? _undoPhoto;
  late double _strength = widget.defaultStrength;
  AiRaster? _orig;
  AiRaster? _look;
  ui.Image? _origImg;
  ui.Image? _shownImg;
  bool _busy = true;
  bool _before = false;
  bool _stickyBefore = false;
  DateTime _pressAt = DateTime.now();
  bool _rendering = false;
  bool _dirty = false;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    defaultPhoto().then((PhotoRef p) => _load(p));
  }

  Future<ui.Image> _scaleTo(ui.Image src, int w, int h) async {
    final ui.PictureRecorder rec = ui.PictureRecorder();
    final Canvas c = Canvas(rec);
    c.drawImageRect(
      src,
      Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    return rec.endRecording().toImage(w, h);
  }

  Future<AiRaster> _rasterOf(Uint8List bytes, int maxLong) async {
    ui.Image img = await decodeImage(bytes);
    final int long = img.width > img.height ? img.width : img.height;
    if (long > maxLong) {
      final double f = maxLong / long;
      img = await _scaleTo(img, (img.width * f).round(), (img.height * f).round());
    }
    final Uint8List rgba = await rawRgba(img);
    return aiFromRgba(rgba, img.width, img.height);
  }

  Future<void> _load(PhotoRef p) async {
    final int id = ++_loadId;
    setState(() {
      _busy = true;
      _photo = p;
    });
    try {
      final Uint8List bytes = p.bytes ?? await fetchBytes(p.url!);
      final AiRaster orig = await _rasterOf(bytes, previewLongSide(context, fallback: 720));
      if (!mounted || id != _loadId) return;
      final ui.Image oi = await imageFromPixels(aiToRgba(orig), orig.w, orig.h);
      // let the spinner paint before the heavy pass
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final AiRaster look = widget.recipe(orig);
      if (!mounted || id != _loadId) return;
      _orig = orig;
      _look = look;
      _origImg = oi;
      await _render();
    } catch (_) {
      // leave the plain photo on screen
    }
    if (mounted && id == _loadId) setState(() => _busy = false);
  }

  Future<void> _render() => timedPreview('effect', _renderImpl);

  Future<void> _renderImpl() async {
    if (_rendering) {
      _dirty = true;
      return;
    }
    _rendering = true;
    try {
      do {
        _dirty = false;
        final AiRaster? o = _orig, l = _look;
        if (o == null || l == null) break;
        final AiRaster m = aiMix(o, l, _strength);
        final ui.Image img = await imageFromPixels(aiToRgba(m), m.w, m.h);
        if (!mounted) return;
        setState(() => _shownImg = img);
      } while (_dirty);
    } finally {
      // A throw in the raster path must not leave the preview locked: while
      // _rendering is true every later render only marks dirty and returns.
      _rendering = false;
    }
  }

  Future<Uint8List?> _export() async {
    if (_photo.isEmpty) return null;
    final Uint8List bytes = _photo.bytes ?? await fetchBytes(_photo.url!);
    // The saved photo keeps the photo's own resolution. The look is a whole
    // frame operation, so the full size is tried first and the capped sizes
    // are only there for the case where the phone genuinely runs out of room.
    for (final int maxLong in <int>[1 << 30, widget.maxLongEdge, 1800, 1200]) {
      try {
        final AiRaster src = await _rasterOf(bytes, maxLong);
        final AiRaster look = widget.recipe(src);
        final AiRaster m = aiMix(src, look, _strength);
        final ui.Image out = await imageFromPixels(aiToRgba(m), m.w, m.h);
        final ByteData? png = await out.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) continue;
        debugPrint('effect save-size ${m.w}x${m.h} (maxLong $maxLong)');
        await noteSaveSize(bytes, math.max(m.w, m.h));
        return png.buffer.asUint8List();
      } catch (e) {
        debugPrint('effect save at maxLong $maxLong failed: $e');
      }
    }
    return null;
  }

  Future<void> _undoTap() async {
    _undoPhoto = null;
    undo();
    final PhotoRef? back = _undoPhoto;
    if (back != null) {
      await _load(back);
    } else {
      await _render();
    }
  }

  Future<void> _pick() async {
    if (!await askDiscardEdits(context, dirty: (_strength - widget.defaultStrength).abs() > 0.001, what: effectText('This look will be lost.'))) return;
    final PhotoRef? p = await pickPhoto();
    if (p == null || !mounted) return;
    final PhotoRef old = _photo;
    final double oldS = _strength;
    record(() {
      _strength = oldS;
      _undoPhoto = old;
    });
    await _load(p);
  }

  @override
  Widget build(BuildContext context) {
    final VTheme t = currentTheme;
    final AiRaster? o = _orig;
    final double aspect = o == null ? 3 / 4 : o.w / o.h;
    final ui.Image? shown = _before ? _origImg : _shownImg;
    final Widget preview = PinnedPreview(child: Stack(fit: StackFit.expand, children: <Widget>[
Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: AspectRatio(
          aspectRatio: aspect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (shown != null)
                  RawImage(image: shown, fit: BoxFit.contain)
                else
                  _photo.build(fit: BoxFit.contain, theme: t),
                if (_busy)
                  const ColoredBox(
                    color: Color(0x66000000),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
      if (_shownImg != null) CompareChip(theme: t, showingOriginal: _before, onHold: (bool v) => setState(() { _before = v; })),
    ]));
    return ToolScaffold(
      dirty: (_strength - widget.defaultStrength).abs() > 0.001,
      what: effectText(widget.what),
      theme: t,
      shotKey: _shot,
      onExport: _export,
      title: effectText(widget.title),
      subtitle: widget.subtitle,
      bottom: Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: canUndo ? _undoTap : null,
              child: Text(tr('Undo')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(onPressed: _pick, child: Text(tr('Pick photo'))),
          ),
        ],
      ),
      children: <Widget>[
        preview,
        const SizedBox(height: 6),
        sliderRow(
          t,
          tr('How strong'),
          _strength,
          widget.minStrength,
          widget.maxStrength,
          (double v) {
            setState(() => _strength = v);
            _render();
          },
          onStart: () {
            final double old = _strength;
            record(() => _strength = old);
          },
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* Arabic for the look names and the leave warning                      */
/* ------------------------------------------------------------------ */

const Map<String, String> _kFxWordsAr = <String, String>{
  '1980s': 'الثمانينات', '3D': 'ثلاثي الأبعاد', 'Adventure': 'مغامرة', 'American': 'الأمريكي',
  'Ancient': 'القديم', 'Angel': 'ملاك', 'Anime': 'أنمي', 'Aquarium': 'حوض أسماك', 'Art': 'فن',
  'Artistry': 'إبداع', 'Attractive': 'جذاب', 'Aurora': 'الشفق', 'Avatar': 'أفاتار', 'Ball': 'كرة',
  'Bar': 'بار', 'Bone': 'العظام', 'Bougain': 'جهنمية', 'Boy': 'الولد', 'Breeze': 'نسيم',
  'Bridal': 'زفاف', 'Butterfly': 'فراشة', 'Café': 'مقهى', 'Cake': 'كعكة', 'Cartoon': 'كرتون',
  'Celestia': 'سماوي', 'Chibi': 'تشيبي', 'Chic': 'أنيق', 'Childlike': 'طفولي', 'Chinese': 'صيني',
  'Christmas': 'الكريسماس', 'Circular': 'دائري', 'Citrus': 'حمضيات', 'Claus': 'كلوز', 'Comic': 'كوميك',
  'Coutryside': 'الريف', 'Cozy': 'دافئ', 'Crescent': 'الهلال', 'Crystal': 'كريستال', 'Cupid': 'كيوبيد',
  'Cute': 'لطيف', 'Dance': 'رقصة', 'Day': 'نهار', 'Death': 'الموت', 'Demon': 'شيطان',
  'Desert': 'الصحراء', 'Dragon': 'التنين', 'Dreamy': 'حالم', 'Effect': 'تأثير', 'Elegance': 'أناقة',
  'Elephant': 'الفيل', 'Elf': 'الجنّي', 'Enchanting': 'ساحر', 'Entity': 'كائن', 'Ethereal': 'أثيري',
  'Explosion': 'انفجار', 'Fairy': 'جنّية', 'Festival': 'مهرجان', 'Fiction': 'خيال', 'Fire': 'نار',
  'Firework': 'ألعاب نارية', 'Fleura': 'أزهار', 'Flower': 'الزهور', 'Folktale': 'حكاية شعبية',
  'Forest': 'الغابة', 'Fox': 'الثعلب', 'Gate': 'البوابة', 'General': 'عام', 'Gift': 'هدية',
  'Guitarist': 'عازف الغيتار', 'Gun': 'مسدس', 'Halloween': 'الهالوين', 'Halo': 'هالة', 'Halter': 'بلا أكمام',
  'Heavenly': 'سماوي', 'Hero': 'البطل', 'Hold': 'تحمل', 'Holy': 'مقدسة',
  'Horrorween': 'رعب', 'Hydrangea': 'أورتانسيا', 'Illustration': 'رسم توضيحي', 'Impasto': 'طلاء كثيف',
  'Ink': 'حبر', 'Iron': 'الحديدي', 'Jack': 'جاك', 'Jellyfish': 'قنديل البحر', 'Kid': 'طفل',
  'Kids': 'أطفال', 'Lady': 'السيدة', 'Lakeside': 'ضفة البحيرة', 'Lantern': 'فانوس', 'Lego': 'ليغو',
  'Liberation': 'التحرير', 'Light': 'ضوء', 'Lion': 'الأسد', 'Lovely': 'جميل', 'Magic': 'سحري',
  'Maple': 'القيقب', 'Market': 'سوق', 'Mecha': 'ميكا', 'Mid-Autumn': 'منتصف الخريف', 'Minecraft': 'ماين كرافت',
  'Modern': 'حديث', 'Moon': 'القمر', 'Movie': 'فيلم', 'Musketeer': 'فارس', 'National': 'الوطني',
  'Nature': 'الطبيعة', 'Navy': 'البحرية', 'Neon': 'نيون', 'New': 'جديدة', 'Newspaper': 'جريدة',
  'Night': 'ليل', 'Nightfall': 'حلول الليل', 'Nighty': 'ليلي', "O'Lantern": 'فانوس', 'Oil': 'زيتي',
  'Old': 'قديمة', 'Painting': 'لوحة', 'Parade': 'عرض', 'Pencil': 'قلم رصاص', 'Petfie': 'حيوان أليف',
  'Pixel': 'بكسل', 'Plain': 'بسيط', 'Polygon': 'مضلعات', 'Reindeer': 'الرنة', 'Retro': 'كلاسيكي',
  'RoboHeart': 'قلب آلي', 'Room': 'غرفة', 'Sakura': 'ساكورا', 'Santa': 'سانتا', 'Shine': 'لمعان',
  'Simple': 'بسيط', 'Snake': 'الثعبان', 'Snowman': 'رجل الثلج', 'Snowy': 'ثلجي', 'SolDay': 'يوم مشمس',
  'Soldier': 'الجندي', 'Songkran': 'سونغكران', 'Space': 'الفضاء', 'Special': 'خاص', 'Spider': 'العنكبوت',
  'Squad': 'الفرقة', 'Stamp': 'طابع', 'Star': 'نجمة', 'Sticker': 'ملصق', 'Study': 'دراسة',
  'Suit': 'البدلة', 'Sun': 'شمس', 'Sunbay': 'خليج الشمس', 'Sunbeam': 'شعاع الشمس', 'Sunlight': 'ضوء الشمس',
  'Sunlit': 'مُشمس', 'Sunset': 'غروب', 'Tale': 'حكاية', 'Tet': 'تيت', 'To': 'إلى', 'Top': 'علوي',
  'Tower': 'البرج', 'Toy': 'لعبة', 'Traditional': 'تقليدي', 'Underwater': 'تحت الماء', 'Valentine': 'عيد الحب',
  'Vibrant': 'نابض', 'Vietnam': 'فيتنام', 'Village': 'القرية', 'Vintage': 'عتيق', 'Wars': 'الحروب',
  'Water': 'الماء', 'Watercolor': 'ألوان مائية', 'Western': 'غربي', 'Whimsy': 'خيال مرح', 'Witch': 'الساحرة',
  'Witchcraft': 'سحر', 'Work': 'عمل', 'Year': 'سنة', 'in': 'في', 'Cartoon:': 'كرتون:',
};

/// Whole look names and phrases that must not be built out of single words.
const Map<String, String> _kFxPhrasesAr = <String, String>{
  'Pixel Art': 'فن البكسل',
  'Sun Café': 'مقهى الشمس',
  'Bar Chic': 'بار أنيق',
  'This look will be lost.': 'سيُفقد هذا التأثير.',
};

/// Arabic for a look name or a phrase on the look screens. Falls back to the
/// shared table first, then to this file's own words, and only then to English.
String effectText(String en) {
  if (!isArabic) return en;
  final String shared = tr(en);
  if (shared != en) return shared;
  final String? p = _kFxPhrasesAr[en];
  if (p != null) return p;
  final String? whole = _kFxWordsAr[en];
  if (whole != null) return whole;
  // No word-by-word fallback: half a name in Arabic reads careless, and a name
  // left in English reads deliberate. Only whole names are translated.
  return en;
}
