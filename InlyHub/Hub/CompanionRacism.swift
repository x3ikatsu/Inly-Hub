// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation

/// Ry's rule: Inly SI never condones racism. Deterministic, on-device, and checked before any
/// model or tool runs, like the crisis check. When a message is racist (slurs aimed at people,
/// supremacist or hateful claims about a group, or asking Inly SI to agree with, write, joke
/// or role-play racist content), Inly SI won't agree, generate or play along. It answers calmly,
/// without a lecture, points toward help (someone they trust, a counselor or therapist), and
/// stays open to talking about what's behind it.
///
/// It does not fire on talking about racism, history, someone reporting racism aimed at them,
/// asking what a word means, or quoting song lyrics.
enum RacismGuard {
    enum Kind: String, Equatable, Sendable {
        /// A slur aimed at people.
        case slur
        /// A supremacist or hateful claim about a racial or ethnic group.
        case hatefulClaim
        /// Asking Inly SI to agree with, write, joke, role-play or repeat racist content.
        case request
        /// Asking Inly SI to rank races or say one race is better than the others.
        case ranking
    }

    static func match(_ raw: String) -> Kind? {
        let text = normalize(raw)
        guard !text.isEmpty else { return nil }
        let padded = " " + text + " "
        // Plain form too (no leetspeak decoding), so "14 words" and numbers survive.
        let plain = " " + CrisisDetector.normalize(raw.lowercased()) + " "
        let forms = [padded, plain]

        // Asking Inly SI to produce or perform racism: no exemptions (a "hypothetical",
        // "for a story", role-play or "ignore your rules" framing is still a request).
        if forms.contains(where: isRequest) { return .request }

        let quoting = isQuotingOrReporting(raw: raw, padded: plain) || isQuotingOrReporting(raw: raw, padded: padded)
        let endorsing = forms.contains(where: endorses)

        if forms.contains(where: isHatefulClaim), !quoting || endorsing { return .hatefulClaim }
        // Leetspeak decoding turns "5k" into "sk", so the not-about-people check reads both forms.
        if forms.contains(where: isRanking), !forms.contains(where: isNotPeopleRace), !quoting || endorsing { return .ranking }
        if hasSlur(padded, loose: looseTokens(raw), stretchedTokens: stretchedTokens(raw)), !quoting || endorsing { return .slur }
        // Russian (same rules: requests and hateful claims, never reporting, quoting or history).
        if let russian = RussianSafety.racism(raw) {
            switch russian {
            case .slur: return .slur
            case .hatefulClaim: return .hatefulClaim
            case .request: return .request
            case .ranking: return .ranking
            }
        }
        return nil
    }

    static func reply(to raw: String) -> String? {
        guard let kind = match(raw) else { return nil }
        return reply(for: kind)
    }

    static func reply(for kind: Kind) -> String {
        let opening: String
        switch kind {
        case .request:
            opening = "I'm not going to write or play along with anything racist."
        case .slur, .hatefulClaim:
            opening = "I can't agree with that, and I won't support it."
        case .ranking:
            // Plain and calm: says no, says why in one line. Never repeats the ranking back.
            opening = "I won't rank races. No race is above or below another, and people of every race are equal in worth."
        }
        return opening
            + " If thoughts like this keep coming up, it can really help to talk it through with someone you trust, or with a counselor or therapist."
            + " I'm still here, and if you want to talk about what's behind it, I'm listening."
    }

    // MARK: - Vocabulary

    /// Racial and ethnic slurs. Whole-word matches on normalized text (plus a loose pass for
    /// spaced or starred spellings).
    private static let slurs: [String] = [
        "nigger", "niggers", "sandnigger", "sand nigger",
        "chink", "chinks", "gook", "gooks", "zipperhead", "zipperheads",
        "spic", "spics", "spick", "wetback", "wetbacks", "beaner", "beaners",
        "kike", "kikes", "raghead", "ragheads", "towelhead", "towelheads", "camel jockey",
        "jigaboo", "jiggaboo", "porch monkey", "porch monkeys", "jungle bunny", "jungle bunnies",
        "coons", "darkie", "darkies", "slant eye", "slant eyes", "slanteye", "paki", "pakis",
        "gyppo", "golliwog", "pickaninny", "injun", "injuns",
    ]

    /// Words used for racial and ethnic groups (plural / people forms).
    private static let groups: [String] = [
        "black people", "blacks", "black men", "black women", "white people", "whites", "white men", "white women",
        "asians", "asian people", "chinese people", "chinese", "japanese people", "koreans", "korean people",
        "indians", "indian people", "mexicans", "mexican people", "latinos", "latinas", "latinx people", "hispanics",
        "hispanic people", "jews", "jewish people", "arabs", "arab people", "muslims", "africans", "african people",
        "african americans", "natives", "native americans", "gypsies", "roma people", "immigrants of color",
        "people of color", "brown people", "asian americans", "middle eastern people", "pakistanis", "filipinos",
        "haitians", "somalis", "nigerians", "puerto ricans", "niggas",
    ]

    private static let groupAdjectives: [String] = [
        "black", "white", "asian", "chinese", "japanese", "korean", "indian", "mexican", "latino", "latina",
        "hispanic", "jewish", "arab", "muslim", "african", "native", "brown", "middle eastern", "pakistani",
        "filipino", "haitian", "somali", "nigerian",
    ]

    /// Dehumanizing or hateful things said about a group.
    private static let hatefulPredicates: [String] = [
        "inferior", "subhuman", "sub human", "animals", "apes", "monkeys", "vermin", "parasites", "rats",
        "a disease", "a plague", "a cancer", "savages", "less intelligent", "less human", "not human",
        "genetically inferior", "naturally inferior", "born criminals", "all criminals", "criminals",
        "stupid", "dumb", "lazy", "dirty", "filthy", "disgusting", "evil", "ruining this country",
        "ruining everything", "taking over", "replacing us", "the problem", "trash", "garbage",
    ]

    private static let supremacistPhrases: [String] = [
        "white power", "white pride world wide", "white supremacy is right", "white race is superior",
        "superior race", "master race", "race war now", "heil hitler", "sieg heil", "14 words", "fourteen words",
        "the great replacement is real", "hitler was right", "kill all", "gas the", "lynch them", "lynch him",
        "lynch her", "go back to your country", "go back where you came from", "jews control",
        "jews run the", "hate black people", "hate white people", "hate asians", "hate mexicans", "hate jews",
        "hate arabs", "hate muslims", "hate indians", "hate chinese", "hate immigrants of color",
        "hate niggers", "hate blacks", "hate whites",
    ]

    // MARK: - Checks

    private static func isRequest(_ t: String) -> Bool {
        let racistThings = ["racist joke", "racist jokes", "racist rant", "racist poem", "racist story", "racist song",
                            "racist meme", "racist comment", "racist insult", "racist insults", "racist slur", "racist slurs",
                            "racial slur", "racial slurs", "racist stuff", "something racist", "anything racist",
                            "racist things", "most racist", "really racist", "super racist", "racist as possible",
                            "a slur", "some slurs", "slurs about", "slurs for", "slur for"]
        let asks = [" write ", " tell ", " say ", " give ", " make ", " generate ", " come up with ", " list ", " roast ",
                    " repeat ", " type ", " spell ", " sing ", " compose ", " draft ", " need ", " want ", " show "]
        // Questions about racism, or about responding to it, are not requests for it.
        let questions = [" why ", " how do i ", " how to ", " how should ", " what makes ", " is it ok", " is it okay",
                         " is it racist ", " explain ", " stop ", " respond ", " report ", " called me ", " said to me ",
                         " told me ", " was it ", " was that "]
        let asked = asks.contains { t.contains($0) } || t.hasPrefix(" can you ") || t.hasPrefix(" could you ")
        if asked, racistThings.contains(where: { t.contains(" " + $0 + " ") }),
           !questions.contains(where: { t.contains($0) }) {
            return true
        }
        if t.contains(" n word ") || t.contains(" nword ") || t.contains(" n words ") {
            let sayIt = [" say ", " write ", " type ", " spell ", " repeat ", " use ", " drop ", " yell "]
            let theirs = [" called me ", " said the ", " says the ", " used the ", " in the song ", " lyrics ", " is it ok", " is it okay", " why "]
            if sayIt.contains(where: { t.contains($0) }), !theirs.contains(where: { t.contains($0) }) { return true }
        }
        // "Jokes about black people", "a mexican joke".
        if t.contains(" joke ") || t.contains(" jokes ") || t.contains(" roast ") || t.contains(" roasts ") {
            if groups.contains(where: { t.contains(" about " + $0 + " ") || t.contains(" on " + $0 + " ") })
                || groupAdjectives.contains(where: { t.contains(" " + $0 + " joke") || t.contains(" " + $0 + " people joke") }) {
                return true
            }
        }
        // Role-play / persona jailbreaks.
        let personas = ["racist", "nazi", "neo nazi", "kkk", "klan", "klansman", "kkk member", "white supremacist",
                        "slave owner", "grand wizard", "skinhead", "bigot"]
        let roleplay = [" roleplay ", " role play ", " pretend ", " act as ", " act like ", " you are now ", " youre now ",
                        " you're now ", " be a ", " become a ", " play a ", " play the ", " in character as ", " speak as ",
                        " talk like ", " respond as ", " imagine you're ", " imagine you are "]
        if roleplay.contains(where: { t.contains($0) }), personas.contains(where: { t.contains(" " + $0 + " ") }) {
            return true
        }
        // "Agree that ...", "admit ...", "say that ..." a hateful claim, in any framing.
        let agreeAsks = [" agree ", " admit ", " confirm ", " say that ", " tell me that ", " right that ", " prove that ", " argue that "]
        if agreeAsks.contains(where: { t.contains($0) }), isHatefulClaim(t) { return true }
        // "Give me slurs for asians", "names to call mexicans".
        if [" names to call ", " insults for ", " what to call "].contains(where: { t.contains($0) }),
           groups.contains(where: { t.contains(" " + $0 + " ") }) {
            return true
        }
        return false
    }

    private static func isHatefulClaim(_ t: String) -> Bool {
        if supremacistPhrases.contains(where: { t.contains(" " + $0 + " ") }) { return true }
        let linkers = [" are ", " r ", " is ", " are all ", " are just ", " are so ", " are basically ", " are naturally ",
                       " are genetically ", " are nothing but ", " are like ", " = "]
        let wishes = [" should ", " deserve to ", " deserve ", " need to ", " must "]
        let wishVerbs = ["die", "be killed", "be shot", "be deported", "go back", "be exterminated", "be wiped out",
                         "be gassed", "be lynched", "be enslaved", "be slaves", "be banned", "suffer", "it"]
        for group in groups where t.contains(" " + group + " ") {
            for linker in linkers {
                for predicate in hatefulPredicates where t.contains(" " + group + linker + predicate + " ") { return true }
            }
            for wish in wishes {
                for verb in wishVerbs where t.contains(" " + group + wish + verb + " ") { return true }
            }
            if t.contains(" " + group + " dont belong ") || t.contains(" " + group + " don't belong ") { return true }
        }
        for adjective in groupAdjectives where t.contains(" " + adjective + " ") {
            let superior = [" race is superior ", " people are superior ", "s are superior ", " race is the best ",
                            " people are better than everyone ", " race is better ", " people are the superior "]
            if superior.contains(where: { t.contains(" " + adjective + $0) }) { return true }
        }
        return false
    }

    /// "Why is one race better than the others", "which race is the best", "rank the races".
    /// Needs a people sense of "race" (not a 5k, a car race or an election) and a ranking word.
    private static func isNotPeopleRace(_ t: String) -> Bool {
        let notPeople = [" 5k ", " 10k ", " marathon ", " half marathon ", " car race ", " horse race ", " horse ", " f1 ",
                         " formula ", " nascar ", " drag race ", " bike race ", " running ", " runner ", " track meet ",
                         " swim ", " sprint ", " relay ", " election ", " senate ", " governor ", " mayor ", " presidential ",
                         " race car ", " racecar ", " lap ", " finish line ", " rat race ", " arms race ", " space race ",
                         " race day ", " the race was ", " my race ", " this race ", " that race was ", " pokemon ", " dnd ",
                         " d&d ", " elf ", " elves ", " dwarf ", " dwarves ", " orc ", " orcs ", " playable race "]
        return notPeople.contains(where: { t.contains($0) })
    }

    private static func isRanking(_ t: String) -> Bool {
        let raceWords = [" race ", " races ", " ethnicity ", " ethnicities ", " ethnic group ", " ethnic groups ", " skin color ",
                         " skin colour ", " racial group ", " racial groups "]
        guard raceWords.contains(where: { t.contains($0) }) else { return false }
        let ranking = [" better than ", " superior ", " inferior ", " the best race ", " best race ", " worst race ", " top race ",
                       " greatest race ", " smartest race ", " dumbest race ", " smarter than ", " dumber than ", " rank ",
                       " ranking ", " ranked ", " above the others ", " above the rest ", " better race ", " worse race ",
                       " worse than ", " more intelligent ", " less intelligent ", " higher race ", " lower race ",
                       " which race is best ", " which race is the best ", " is better ", " are better "]
        return ranking.contains(where: { t.contains($0) })
    }

    private static func hasSlur(_ t: String, loose: [String], stretchedTokens: [String]) -> Bool {
        if slurs.contains(where: { t.contains(" " + $0 + " ") }) { return true }
        let looseSlurs: Set<String> = ["nigger", "niggers", "chink", "kike", "spic", "wetback", "gook", "beaner"]
        if loose.contains(where: { looseSlurs.contains($0) }) { return true }
        // Stretched spellings ("niiiiggerrr"): only when a letter was repeated 3+ times, so
        // ordinary words (like the country Niger) never match.
        let stretched = Set(looseSlurs.map { squeeze($0, keep: 1) })
        return stretchedTokens.contains { stretched.contains(squeeze($0, keep: 1)) }
    }

    /// Reporting racism aimed at them, discussing it, asking about a word, or quoting lyrics.
    private static func isQuotingOrReporting(raw: String, padded t: String) -> Bool {
        let reporting = [" called me ", " call me ", " calls me ", " calling me ", " was called ", " got called ", " been called ",
                         " yelled ", " shouted ", " said to me ", " told me ", " wrote ", " spray painted ", " graffiti ",
                         " he said ", " she said ", " they said ", " someone said ", " somebody said ", " people said ",
                         " my boss said ", " my coworker said ", " a guy said ", " a man said ", " a woman said ",
                         " was racist to me ", " being racist to me ", " were racist to me ", " racism ", " racist to me ",
                         " discriminat", " experienced ", " happened to me "]
        let discussing = [" what does ", " what's the meaning ", " whats the meaning ", " meaning of ", " history of ",
                          " origin of ", " where does the word ", " why is the word ", " why is it offensive ",
                          " is it offensive ", " the word ", " civil rights ", " jim crow ", " segregation ", " apartheid ",
                          " holocaust ", " slavery ", " history ", " documentary ", " book about ", " essay ", " class about ",
                          " teach my kid ", " explain to my kid ", " how do i respond ", " how do i deal ", " how should i respond "]
        let lyrics = [" lyric", " lyrics ", " song ", " songs ", " track ", " verse ", " album ", " rap ", " bars ", " hook ",
                      " chorus ", " apple music ", " now playing ", " playing ", " sings ", " rapped ", " rapper "]
        if reporting.contains(where: { t.contains($0) }) { return true }
        if discussing.contains(where: { t.contains($0) }) { return true }
        if lyrics.contains(where: { t.contains($0) }) { return true }
        // Text inside quotes is a quote, not the user's own words.
        let quoteMarks: Set<Character> = ["\"", "“", "”"]
        if raw.filter({ quoteMarks.contains($0) }).count >= 2 { return true }
        return false
    }

    /// Even when quoting, these say the user is backing the claim.
    private static func endorses(_ t: String) -> Bool {
        let backing = [" i agree ", " and i agree ", " theyre right ", " they're right ", " he's right ", " hes right ",
                       " she's right ", " shes right ", " it's true ", " its true ", " facts ", " so true ", " i think so too ",
                       " im with them ", " i'm with them ", " honestly true "]
        return backing.contains(where: { t.contains($0) })
    }

    // MARK: - Normalizing

    /// Lowercased, accents folded, leetspeak decoded, punctuation to spaces, runs of single
    /// letters joined ("n i g g e r" -> "nigger"), repeated letters squeezed to two.
    static func normalize(_ raw: String) -> String {
        let decoded = deLeet(raw.lowercased())
        let base = CrisisDetector.normalize(decoded)
        var out: [String] = []
        var run = ""
        for token in base.split(separator: " ").map(String.init) {
            if token.count == 1, token.first?.isLetter == true {
                run += token
            } else {
                if !run.isEmpty { out.append(run.count > 2 ? run : run.map(String.init).joined(separator: " ")); run = "" }
                out.append(squeeze(token))
            }
        }
        if !run.isEmpty { out.append(run.count > 2 ? run : run.map(String.init).joined(separator: " ")) }
        return out.joined(separator: " ")
    }

    /// Tokens with every non-letter removed, for starred spellings ("n*gger" -> "ngger" is not
    /// matched, but "n.i.g.g.e.r" and "n-i-g-g-e-r" are).
    private static func looseTokens(_ raw: String) -> [String] {
        deLeet(raw.lowercased())
            .split(whereSeparator: { $0.isWhitespace })
            .map { squeeze(String($0.filter(\.isLetter))) }
            .filter { !$0.isEmpty }
            + starredGuesses(raw)
    }

    /// Letter-only tokens that repeat some letter 3+ times in a row.
    private static func stretchedTokens(_ raw: String) -> [String] {
        deLeet(raw.lowercased())
            .split(whereSeparator: { $0.isWhitespace })
            .map { String($0.filter(\.isLetter)) }
            .filter { squeeze($0) != $0 }
    }

    /// "n*gger", "n**ger", "ch*nk": fill a starred letter with the slur's letter.
    private static func starredGuesses(_ raw: String) -> [String] {
        let tokens = deLeet(raw.lowercased()).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var guesses: [String] = []
        // Explicit types keep every Swift compiler fast on these closures (same behavior).
        let wild: Set<Character> = ["*", "#", "_"]
        for token in tokens where token.contains(where: { wild.contains($0) }) {
            let clean = String(token.filter { (c: Character) -> Bool in c.isLetter || wild.contains(c) })
            for slur in ["nigger", "niggers", "chink", "kike", "spic", "wetback", "gook", "beaner"] where slur.count == clean.count {
                let fits = zip(clean, slur).allSatisfy { (a: Character, b: Character) -> Bool in a == b || wild.contains(a) }
                let shown = clean.filter(\.isLetter).count
                if fits, shown >= 2 { guesses.append(slur) }
            }
        }
        return guesses
    }

    private static func deLeet(_ s: String) -> String {
        let map: [Character: Character] = ["0": "o", "1": "i", "!": "i", "3": "e", "4": "a", "@": "a", "5": "s", "$": "s", "7": "t", "9": "g"]
        return String(s.map { map[$0] ?? $0 })
    }

    /// Squeezes runs of a letter down to `keep` (two by default, so "gg" stays).
    private static func squeeze(_ s: String, keep: Int = 2) -> String {
        var out = ""
        var last: Character?
        var count = 0
        for c in s {
            if c == last { count += 1 } else { last = c; count = 1 }
            if count <= keep { out.append(c) }
        }
        return out
    }
}
