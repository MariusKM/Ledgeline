# Decisions

What we decided and why, newest first. Ideas and open questions are in [TODO.md](TODO.md).

## Current state

Version 0.7.0. The tricks added in 0.6.0 and 0.7.0 pass the automated tests but have not been tried in
the game yet.

## 0.7.0 (2026-12-28): Weapon Flip

- **Added Weapon Flip:** draw or sheathe your weapon in the air with the sheathe key (Z), 100 points.
  This is what the in-game test of "weapon swap" had meant.
- **It needs the key press and a real change of the weapon state.** Casting can draw or sheathe a weapon
  too, and that must not give away a second trick.
- **Weapon Swap stays as its own trick** for equipping another weapon.
- **Runs and H-O-R-S-E need 0.7.0 for everyone,** for the same reasons as in 0.6.0.

## 0.6.0 (2026-12-28): tricks in the air and after landing

Tested in the game first, using `/ledge debug`:

| Action in the air | Result |
|---|---|
| Emotes | Do not work: "You can't do that while moving" |
| Drawing or sheathing the weapon (Z) | Works |
| Instant spell on yourself | Works |

- **Added Spellflip, Weapon Swap, Fakie and Take a Seat**, 100 points each. A Moonflip stays at 150.
- **All spells count as one trick.** Otherwise cycling through spells would get around the repeat penalty.
- **Only spells the player starts count.** The game also reports casts the player did not start, so a
  Spellflip needs both the "sent" and the "succeeded" event.
- **A late Spellflip or Weapon Swap is ignored, not a bail.** The game confirms these with a delay, so
  being late is not always the player's fault. A late Moonflip still bails.
- **Drawing or sheathing a weapon does not count.** Changed in 0.7.0.
- **A Fakie needs no spin.** Jumping off backwards and landing the same way counts too.
- **Take a Seat goes by the key press or `/sit`.** The game does not tell add-ons whether you sit.
- **H-O-R-S-E: an unplanned Fakie does not spoil a try,** because a few steps back happen by accident.
- **Runs and H-O-R-S-E need 0.6.0 for everyone.** Runs compare points, and older versions cannot read
  H-O-R-S-E chains with the new tricks.

## 0.5.1 (2026-12-28): clean bonus for spins only

- **A straight jump without a spin is a normal landing.** With the bonus, almost every jump paid extra.

## 0.5.0 (2026-12-28): clean landings

- **Landings are rated by rotation since take-off,** to the nearest 180 degrees, so a 180 can be clean.
  Travel direction would punish strafe jumps and does not exist for a jump on the spot.
- **Clean: within 30 degrees, +25%. Sketchy: more than 60 off, half points.** The combo goes on either way.
- **Run invitations carry a scoring number.** Versions that score differently ignore each other's runs.

## Left out on purpose

- **Blink, leaps, Levitate and Slow Fall.** Height is worked out from time in the air, so these would
  give wrong heights.
- **Attacks.** Scoring pauses in combat.
