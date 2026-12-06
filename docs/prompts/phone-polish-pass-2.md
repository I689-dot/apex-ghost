# Phone polish pass 2 (2026-12-05)

The user's list after playing the phone build (their words in quotes), with four reference pictures from F1 games and
a mobile racer (the racing line as coloured plates on the road, a chevron at the nose; a big map in the corner).
Godot app only. Status: todo / done <commit>.

## Driving
- [x] 1 (6a2e5aa: touch brake eases with lock, stability control) "On phone, when pressing the brake and steering you drift and is impossible to drive."
- [x] 2 (67e9c73) "You always leave a mark on the road when braking, that is not realistic, just on some cases, look for
  information on this" (marks when a tyre locks or slides hard, not under every brake).
- [x] 3 (9275237: put back when fallen near the road) "There are some places in all the available maps where you can fall below the map."

## Look
- [x] 4 (57155de: clear glass, a cabin fill light) "When driving on the first camera (cockpit) it looks dark (the outside)."
- [x] 5 (5dbe594: the light filter on phones) "The shadows look way too triangled or quadrilateral: instead of a diagonal line you see stair-stepped lines."
- [x] 6 (the racing-line plates commit) "The racing lines should be more modern and better, use the images and real sources on the internet to look
  on other games how they do this."

## Phone UI
- [x] 7 (59ddb5e) "The map should be a little bit bigger in phone."
- [x] 8 (MobileRaceSetup: one screen, pills, no briefing) "The way of showing the settings for the race when clicking start race is not that intuitive in phone ... so
  much information that you have to scroll; look for better ways, best practices."

## Testing
- [x] 9 (b6c9246; to switch on on the phone) "Give me infinite coins on my phone for testing" (debug builds only; the server's coins stay the server's).

Order: 9, 7, 2, 3, 1, 4, 5, 6, 8.
