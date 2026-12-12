/// Curated "top changes" highlights per version, shown in the What's Changed
/// bottom sheet. Deliberately shorter and plainer than `CHANGELOG.md` — this
/// is a quick user-facing summary, not the full technical changelog.
///
/// Keep in sync with `CHANGELOG.md` when tagging a release: add an entry
/// here for any version worth surfacing to users. A version with no entry
/// simply shows no What's Changed sheet for that update.
const Map<String, List<String>> releaseNotes = {
  '0.8.13': ['YOU CAN NOW DELETE A WALK FROM YOUR ACTIVITY HISTORY'],
  '0.8.21': [
    'COMMUNITY STATS NOW SAY "TOTAL ACTIVITIES", NOT "TOTAL WALKS"',
  ],
  '0.8.22': [
    'DOWNLOADED COUNCIL AREAS NOW SHOW ON THE MAP, EVEN WITHOUT A SIGNAL',
    'TURN ON THE COUNCIL DATA GAPS LAYER TO SEE THEM',
  ],
  '0.8.23': [
    'MOROW NOW TELLS YOU WHEN A NEWER VERSION IS AVAILABLE',
    'TAP THE BANNER AT THE TOP OF THE MAP TO DOWNLOAD IT',
  ],
  '0.8.24': [
    'DOWNLOAD AN AREA NOW SHOWS HOW BIG EACH DOWNLOAD IS',
    'PATH DATA LOADS MORE RELIABLY WHEN THE MAP DATA SERVER IS BUSY',
  ],
  '0.8.25': [
    'A WALK OR DRIVE IS NO LONGER UPLOADED TO OPENSTREETMAP TWICE',
    '"COULDN\'T LOAD PATH DATA" SHOULD APPEAR MUCH LESS OFTEN',
  ],
  '0.8.26': [
    'DELETING A WALK NOW TAKES ITS PATHS OFF YOUR MAP',
    'UPDATE BANNER ONLY SHOWS ONCE THE NEW VERSION IS READY TO DOWNLOAD',
  ],
  '0.8.27': [
    'DELETING AN UPLOADED WALK CAN NOW REMOVE ITS TRACE FROM OPENSTREETMAP TOO',
  ],
  '0.8.28': [
    'YOU CAN NOW IMPORT A PAST WALK FROM A GPX FILE',
    'TAP THE IMPORT BUTTON AT THE TOP OF ACTIVITY HISTORY',
  ],
  '0.8.29': [
    'MOROW CAN NOW KEEP RECORDING WITH THE SCREEN LOCKED',
    'IT ASKS ONCE, THE FIRST TIME YOU RECORD',
    'MOROW HAS MOVED TO GITHUB: NEW VERSIONS ARE PUBLISHED THERE',
  ],
};

/// Returns the curated highlights for [version], or `null` if none exist.
List<String>? releaseNotesFor(String version) => releaseNotes[version];
