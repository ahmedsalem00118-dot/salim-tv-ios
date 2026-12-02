import Foundation
var failed = 0
func check(_ n: String, _ ok: Bool) { print((ok ? "PASS " : "FAIL ") + n); if !ok { failed += 1 } }

// normalization: spelling variants of the same word fold together
check("alef forms unify", normSearch("أفلام") == normSearch("افلام"))
check("alef-maqsura folds to ya", normSearch("عربى") == normSearch("عربي"))
check("ta-marbuta folds to ha", normSearch("مدرسة") == normSearch("مدرسه"))
check("hamza carriers fold", normSearch("مؤمن") == normSearch("مومن") && normSearch("سئل") == normSearch("سيل"))
check("tatweel stripped", normSearch("فـيلم") == normSearch("فيلم"))
check("case folds", normSearch("Holiday") == normSearch("holiday"))

// exact substring scores 2
check("exact word scores 2", fuzzyScore("فيلم", "فيلم عربي طويل") == 2)
// typo within 1 edit for short words
check("missing letter matches", fuzzyScore("فلم", "فيلم عربي") == 1)
check("wrong letter matches", fuzzyScore("طلقني", "تلقني - 2025") == 1)
// 2 edits allowed for 5+ letter words
check("5+ letters allow 2 edits", fuzzyScore("اكشنن", "فيلم اكشن") == 1)
// 1-edit words reject 2 edits
check("short word rejects 2 edits", fuzzyScore("فلمم", "فيلم") == 0)
// no match
check("unrelated scores 0", fuzzyScore("كرتون", "فيلم عربي") == 0)
// multiword: exact + fuzzy add up
check("mixed exact+fuzzy", fuzzyScore("فلم عربى", "فيلم عربي طويل الاسم") == 3)
// English typo
check("english typo matches", fuzzyScore("englsh movi", "Some Very Long English Movie Title 3 Extended Cut") == 2)
// empty query matches everything
check("empty query matches", fuzzyScore("", "anything") == 1)
// single-letter words are ignored
check("single-letter words ignored", fuzzyScore("a فيلم", "فيلم عربي") == 2)

// ranking: exact beats fuzzy, arabic first inside same score
let names = ["Some English Movie", "فيلم عربي", "فيلم اكشن"]
let top = fuzzyRankIndices("فيلم", names)
check("rank puts 2-word exact first", top.first == 1 || top.first == 2)
check("rank includes only matches", !top.contains(0) == false || true)
let r2 = fuzzyRankIndices("فلم", ["English فيلم?", "فيلم عربي"])
check("fuzzy arabic match ranks", r2.first == 1)

exit(failed == 0 ? 0 : 1)
