"""Select one stock dome weapon for the Dome Weapon IDs fixtures."""
import os

WEAPONS = {
    "laser": "dome1",
    "sword": "dome2",
    "artillery": "dome3",
    "tesla": "dome4",
    "turrets": "dome5",
}
MIXED_GAME_SCENARIOS = ("preview", "local", "lan")


# Expose the mod's weapon selector to the shared fixture runner
def add_arguments(parser):
    parser.add_argument("--weapon", choices=tuple(WEAPONS),
                        help="Dome weapon for preview or smoke tests (default: laser)")


# Validate the fixture and pass the selected dome and weapon to Godot
def game_arguments(parser, args):
    if args.test == "solo":
        # Use the game's native single-player startup without a split-screen fixture
        return []
    if args.test not in MIXED_GAME_SCENARIOS:
        parser.error("--weapon requires a gameplay fixture")
    # Prefer the explicit flag over the Make variable and use laser by default
    weapon = args.weapon or os.environ.get("WEAPON") or "laser"
    if weapon not in WEAPONS:
        parser.error(f"unknown WEAPON={weapon!r}; choose {', '.join(WEAPONS)}")
    return [f"--dk-dome={WEAPONS[weapon]}", f"--dk-weapon={weapon}"]
