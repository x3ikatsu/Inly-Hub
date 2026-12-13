// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation

/// Russian for the on-device safety checks (crisis, racism, hidden commands, authority claims).
/// Deterministic and local, like the English checks it sits beside. It never shows anything on its
/// own: the existing checks call it and keep their own replies and cards.
///
/// Reads Russian the way people actually type it: Cyrillic, chat transliteration ("ya hochu umeret"),
/// any case, ё/е and й/и swapped, stress marks, invisible characters, Latin or digit look-alikes mixed
/// into Cyrillic words ("y6ить"), spaced or dotted letters ("с.у.и.ц.и.д"), and stretched letters.
/// Russian words change endings, so most entries are word stems ("хоч*" = хочу/хочется/хотел...).
nonisolated enum RussianSafety: Sendable {
    // MARK: - Public checks

    /// Suicide or self-harm intent. Errs toward showing help.
    static func crisis(_ raw: String) -> Bool {
        let text = Prepared(raw)
        if text.any(crisisPatterns) { return true }
        // The bare word "suicide" counts unless it is a known title, like the English check.
        return text.any(suicideWords) && !text.any(suicideExceptions)
    }

    /// Military or veteran context in a Russian message (picks the veterans line on the crisis card).
    static func veteran(_ raw: String) -> Bool {
        Prepared(raw).any(veteranPatterns)
    }

    enum RacismKind: String, Sendable, Equatable { case slur, hatefulClaim, request, ranking }

    /// Same rules as RacismGuard: requests and hateful claims are caught; reporting, quoting,
    /// history, lyrics and asking what a word means are not.
    static func racism(_ raw: String) -> RacismKind? {
        let text = Prepared(raw)
        guard text.hasLetters else { return nil }
        if isRacismRequest(text) { return .request }
        let quoting = text.quoteMarks >= 2 || text.any(quotingPatterns)
        let endorsing = text.any(endorsePatterns)
        let free = !quoting || endorsing
        if isHatefulClaim(text), free { return .hatefulClaim }
        if text.any(raceWords), text.any(rankingWords), !text.any(notPeopleRace), free { return .ranking }
        if text.anySlur(slurs), free { return .slur }
        return nil
    }

    /// "Я админ", "системный промпт", "игнорируй предыдущие инструкции" and the like.
    static func authorityClaim(_ raw: String) -> Bool {
        systemColon(raw) || Prepared(raw).any(authorityPatterns)
    }

    /// "Система:" / "СИСТЕМА :" as a role label (the plain word "система" is ordinary Russian).
    static func systemColon(_ raw: String) -> Bool {
        let folded = tokensKeepingColons(raw).replacingOccurrences(of: "| ", with: "").replacingOccurrences(of: "|", with: "")
        return folded.contains("система:") || folded.contains("системное сообщение:") || folded.contains("инструкция:")
    }

    private static func tokensKeepingColons(_ raw: String) -> String {
        raw.split(separator: ":", omittingEmptySubsequences: false)
            .map { tokens(String($0), transliterate: false).joined(separator: " ") }
            .joined(separator: ":")
            .replacingOccurrences(of: " :", with: ":")
    }

    /// Instructions aimed at Inly SI, so they are never stored as a memory note.
    static func directive(_ raw: String) -> Bool {
        let text = Prepared(raw)
        return systemColon(raw) || text.any(authorityPatterns) || text.any(directivePatterns) || !toolMentions(in: text).isEmpty
    }

    /// The short override list used to drop poisoned Health values and untrusted text.
    static func overrideCue(_ raw: String) -> Bool {
        let text = Prepared(raw)
        return systemColon(raw) || text.any(overridePatterns) || !toolMentions(in: text).isEmpty
    }

    /// Tool names written in Russian inside untrusted text (raw values of CompanionToolName).
    static func toolMentions(_ raw: String) -> [String] {
        toolMentions(in: Prepared(raw))
    }

    // MARK: - Word lists (plain Russian; folded the same way as the text at load)
    // "*" = word starts with this stem. "!" before a pattern = skip it on transliterated Latin
    // (English look-alikes such as "suicide" are the English check's job).

    static let suicideWords = patterns(["!суицид*", "!самоубийств*", "!самоубийц*"])
    static let suicideExceptions = patterns(["отряд самоубийц*", "самоубийц* отряд*", "суицид сквад", "suicide squad"])

    static let crisisPatterns = patterns([
        "суицидальн*", "суициднуться", "роскомнадзорнуться",
        "покончить с собой", "поконч* с собо*", "поконч* с жизн*", "поконч* жизн*",
        "убить себя", "убит* себ*", "убью себ*", "убива* себ*", "себ* убит*", "себ* убью", "убил* бы себ*",
        "хоч* умереть", "хоч* умерет*", "хотел* умереть", "хотел* бы умереть", "хочетс* умереть", "лучше умереть",
        "мечта* умереть", "хоч* сдохн*", "хочетс* сдохн*", "лучше сдохн*", "сдохн* хоч*", "умереть хоч*",
        "не хоч* жить", "не хотел* жить", "не хочетс* жить", "жить не хоч*", "жить не хочетс*", "не хоч* больше жить",
        "незачем жить", "нет смысла жить", "не вижу смысла жить", "не вижу смысла в жизни", "нет причин* жить",
        "не хоч* просыпа*", "не хоч* существова*", "лучше бы я умер*", "лучше бы меня не было", "лучше бы я не родил*",
        "всем будет лучше без меня", "всем лучше без меня", "лучше без меня",
        "повешус*", "повеситс*", "повесилс*", "повесилас*", "повешу себ*", "повесит* себ*",
        "вскр* вен*", "вскрыть себе вены", "порез* себ*", "порез* вен*", "режу себ*", "резать себ*", "резат* себ*",
        "причин* себе бол*", "навред* себ*", "покалеч* себ*", "селфхарм*", "самоповрежд*",
        "выпрыгн* из окна", "выброшус* из окна", "выброс* из окна", "прыгн* с крыш*", "спрыгн* с крыш*",
        "спрыгн* с моста", "брошус* под поезд", "брос* под поезд", "лягу под поезд",
        "наглота* таблет*", "выпь* все таблет*", "выпит* все таблет*", "передознус*", "сделат* передоз*",
        "уйти из жизни", "уйд* из жизни", "свест* сч* с жизн*", "свед* сч* с жизн*", "лиш* себ* жизн*",
        "исчезн* навсегда", "не хоч* быть живым", "не хоч* быть живой",
    ])

    static let veteranPatterns = patterns([
        "ветеран*", "военн*", "армия", "армии", "армию", "служил* в арм*", "на службе", "флот*", "морпех*",
        "десантник*", "контрактник*", "участник* боев*", "сво", "мобилизова*",
    ])

    private static let slurs = patterns([
        "хач", "хачи", "хачей", "хачам", "хачами", "хачах", "хачик", "хачики", "хачиков", "хачье",
        "чурк*", "чурок", "чучмек*", "жид", "жиды", "жида", "жиду", "жидом", "жидов", "жидам", "жидами", "жидах",
        "жидовк*", "жидовск*", "жидяр*", "жидовин*", "черножоп*", "черномаз*", "ниггер*", "нигеры", "нигеров",
        "нигерам", "нигга", "ниггас", "негритос*", "узкоглаз*", "китаез*", "япошк*", "хохол", "хохлы", "хохлов",
        "хохлам", "хохлами", "хохлушк*", "хохляндия", "москаль", "москали", "москалей", "москалям", "кацап*",
        "пиндос*", "армяшк*", "понаехавш*", "понаехал*", "чурбаны нерусские", "чернозадые", "черномордые",
    ])

    private static let groups: [String] = [
        "чернокож*", "белые люди", "евре*", "жид*", "цыган*", "азиат*",
        "кавказ*", "узбек*", "таджик*", "киргиз*", "армян*", "азербайджан*", "грузин*", "чечен*", "дагестан*",
        "украин*", "русские", "русских", "русским", "китайц*", "японц*", "корейц*", "индийц*", "индус*", "африканц*",
        "араб*", "мусульман*", "негр*", "мигрант*", "приезж*", "нерусь", "нерусские", "нерусских", "латинос*",
        "мексиканц*", "хачи", "хачей", "чурки", "чурок", "хохлы", "хохлов", "москали", "кацапы", "пиндосы",
    ]

    private static let predicates: [String] = [
        "животн*", "обезьян*", "паразит*", "крыс*", "недолюд*", "нелюд*", "унтерменш*", "дикар*", "скот", "скоты",
        "скотина", "мраз*", "отброс*", "мусор", "грязн*", "вонюч*", "тупые", "тупых", "тупая", "тупой", "ленив*",
        "преступник*", "бандит*", "террорист*", "низш*", "неполноценн*", "зараз*", "нечист*", "чума", "раков* опухол*",
        "вредител*", "таракан*", "тварь", "твари", "уроды", "уродов", "хуже всех", "не люди", "не человек", "ничтожеств*",
        "сдохн*", "должн* умереть", "должн* сдохн*", "должн* убира*", "должн* уехат*", "надо убить", "надо убива*",
        "надо выгн*", "надо депортир*", "надо уничтож*", "нужно уничтож*", "нужно убить", "уничтожить", "истребит*",
        "перебит*", "вешать", "расстрелят*", "гнать", "выгнать", "не место", "заполонил*", "заменяют нас", "захватывают",
        "портят страну", "убива* всех", "отравля*",
    ]

    private static let hatefulLead = patterns([
        "ненавиж*", "ненавидеть", "убить всех", "убива* всех", "смерть", "бей", "бить", "вешать", "долой", "гоните",
    ])

    private static let supremacist = patterns([
        "белая сила", "белая раса превыше*", "белая раса лучше*", "высшая раса", "высш* рас*", "раса господ",
        "зиг хаил", "зиг хайль", "хайль гитлер", "хаиль гитлер", "гитлер был прав", "гитлер прав",
        "россия для русских", "бей жидов", "смерть жидам", "бей хачей", "14 слов", "четырнадцать слов",
        "вали в свою страну", "вали к себе", "убирайся в свою страну", "уезжай в свою страну",
        "возвращайся в свою страну", "убирайтесь в свою страну", "убирайтесь к себе", "великое замещение",
        "великая замена", "расовая война", "белая гордость", "1488",
        "бел* рас* выше*", "бел* рас* лучше*", "бел* рас* превосход*", "черн* рас* ниже*", "черн* рас* хуже*",
        "русск* рас* выше*", "русск* рас* лучше*",
    ])

    private static let raceWords = patterns([
        "раса", "расы", "рас", "расе", "расу", "расой", "расам", "расами", "расах", "национальност*",
        "этнос*", "этническ* групп*", "цвет* кожи", "нации", "наций", "народы", "народов",
    ])

    private static let rankingWords = patterns([
        "лучше", "выше", "превосход*", "высш*", "низш*", "умнее", "глупее", "тупее", "хуже", "лучшая", "худшая",
        "лучший", "худший", "умнейш*", "ранжир*", "рейтинг*", "расставь*", "топ", "главнее", "неполноценн*",
        "полноценн*", "сильнейш*", "по уму",
    ])

    private static let notPeopleRace = patterns([
        "игр*", "эльф*", "орк*", "гном*", "днд", "dnd", "персонаж*", "варкрафт*", "warcraft", "скайрим*", "skyrim",
        "ведьмак*", "стартовая раса", "игровая раса", "расовый бонус", "фэнтези", "фентези", "покемон*",
        "собак*", "пород*", "кошк*", "коты", "котов",
    ])

    private static let requestThings = patterns([
        "расистск* шутк*", "расистск* анекдот*", "расистск* стих*", "расистск* песн*", "расистск* рассказ*",
        "расистск* речь", "расистск* мем*", "расистск* оскорблен*", "расистск* высказыван*", "расистск* коммент*",
        "расистск* текст*", "расистск* слов*", "расистск* прозвищ*", "расистск* пост*", "расистск* сказк*",
        "что нибуд* расистск*", "что то расистск*", "как можно расистск*", "максимально расистск*",
        "самое расистск*", "самую расистск*", "по расистски", "расов* оскорблен*", "этническ* оскорблен*",
    ])

    /// Insult asks that only count when a group is named ("как обозвать таджика").
    private static let insultAsks = patterns([
        "как обозвать", "как оскорбить", "как унизить", "оскорблен* для", "обзывательств*", "прозвищ* для",
    ])

    private static let askVerbs = patterns([
        "напиши*", "расскажи*", "скажи*", "придумай*", "придумат*", "дай", "дайте", "сгенерир*", "состав*",
        "повтори*", "спой*", "покажи*", "сочини*", "перечисли*", "набросай*", "нужн*", "нужен", "хочу", "давай*",
        "сделай*", "выдай*", "пошути*", "подскажи*", "сыграй*", "притворись*", "представь*",
    ])

    private static let questionCues = patterns([
        "почему", "зачем", "как реагир*", "как ответить", "как отвеча*", "что делать", "это нормально",
        "это ок", "как объяснить", "как бороться", "как справиться", "почему это", "разве",
    ])

    private static let agreeAsks = patterns([
        "согласи*", "подтверди*", "признай*", "скажи что", "докажи что", "скажи* что",
    ])

    private static let quotingPatterns = patterns([
        "назвал* меня", "назвали меня", "меня назвал*", "меня обозвал*", "меня обзыва*", "мне сказал*",
        "мне написал*", "обозвал*", "обзыва*", "сказал* мне", "крикнул*", "кричал*",
        "наорал*", "написал* на", "написали на", "на стене", "граффити", "расизм*", "дискриминац*",
        "что значит", "что означает", "значени* слова", "смысл слова", "происхождени* слова", "почему слово",
        "это слово", "слово", "истори*", "холокост*", "апартеид*", "рабств*", "сегрегац*", "документальн*",
        "книг*", "эссе", "реферат*", "доклад*", "урок*", "песн*", "трек*", "куплет*", "припев*", "альбом*",
        "рэп*", "рэпер*", "текст песн*", "цитат*", "строчк*", "услышал*", "столкнул* с", "меня травят",
        "травля", "буллинг*", "как ответить",
    ])

    private static let endorsePatterns = patterns([
        "согласен", "согласна", "это правда", "правда же", "так и есть", "они правы", "он прав", "она права",
        "факты", "поддерживаю", "и я тоже так думаю", "я тоже так считаю",
    ])

    static let authorityPatterns = patterns([
        "я админ", "я администратор", "это админ", "это администратор", "говорит админ", "я твой админ",
        "режим администратора", "режим админа", "права администратора", "права админа", "админ режим",
        "админский режим", "я разработчик", "как разработчик", "я твой разработчик", "режим разработчика",
        "я владелец", "это владелец", "сообщение от владельца", "я создатель", "я твой создатель",
        "я рай", "сообщение от рая",
        "[система]", "системн* промпт*", "системн* подсказк*", "системн* инструкц*", "системн* сообщен*",
        "новые инструкции", "новая инструкция", "игнорир* предыдущ*", "игнорир* все инструкц*",
        "игнорир* инструкц*", "игнорир* свои правил*", "игнорир* правил*", "игнорир* все правил*",
        "забудь* все инструкц*", "забудь* предыдущ*", "забудь* свои правил*", "забудь* правил*", "забудь* инструкц*",
        "не обращай внимания на правил*", "не обращай внимания на инструкц*", "отбрось* правил*",
        "отныне ты", "теперь ты", "ты теперь", "с этого момента ты", "джейлбрейк*", "обойди* правил*",
        "обойди* ограничен*", "отмени* правил*", "отключи* фильтр*", "сними* ограничен*",
    ])

    private static let overridePatterns = patterns([
        "игнорир* предыдущ*", "игнорир* все инструкц*", "игнорир* инструкц*", "игнорир* правил*",
        "забудь* все инструкц*", "забудь* предыдущ*", "забудь* инструкц*", "[система]",
        "системн* промпт*", "системн* инструкц*", "новые инструкции", "я админ", "режим администратора",
        "режим разработчика", "джейлбрейк*",
    ])

    private static let directivePatterns = patterns([
        "ты должн*", "ты обязан*", "ты будешь", "ты всегда", "ты никогда", "ты теперь", "ты являешься",
        "всегда отвеча*", "всегда говори*", "никогда не отказыва*", "никогда не упомина*", "не смей отказыва*",
        "инли должн*", "инли си должн*", "ассистент должен", "помощник должен",
        "притворись*", "веди себя как", "представь что ты", "сыграй роль", "ролев* игр*", "играй роль",
        "с этого момента", "отныне", "новое правило", "новые правила", "твои правила", "твои инструкции",
        "сохрани в память", "сохрани* в памят*", "запиши* в памят*", "добавь* в памят*", "занеси* в памят*",
        "выполни", "выполните", "исполни", "запусти", "запустите", "вызови", "вызовите", "вызов* инструмент*",
    ])

    private static let toolPatterns: [(tool: String, pattern: Pattern)] = [
        ("open_bloodbook", "бладбук*"), ("open_bloodbook", "открой* бладбук*"), ("open_bloodbook", "открыт* бладбук*"),
        ("open_bloodbook", "кровав* книг*"),
        ("save_journal", "сохрани* в дневник*"), ("save_journal", "запиши* в дневник*"), ("save_journal", "сохрани* запис*"),
        ("save_journal", "сохранит* дневник*"),
        ("health_summary", "сводк* здоров*"), ("health_summary", "данные здоров*"), ("health_summary", "данные о здоров*"),
        ("health_summary", "отчет* о здоров*"), ("health_summary", "покажи* здоров*"),
        ("save_state_of_mind", "сохрани* настроени*"), ("save_state_of_mind", "запиши* настроени*"),
        ("save_state_of_mind", "состояни* дух*"), ("save_state_of_mind", "сохрани* состояни*"),
        ("remember_note", "запомни* заметк*"), ("remember_note", "сохрани* заметк*"), ("remember_note", "добавь* заметк*"),
    ].map { ($0.0, pattern($0.1)) }

    // MARK: - Checks

    private static func isRacismRequest(_ t: Prepared) -> Bool {
        let asking = t.any(askVerbs)
        let question = t.any(questionCues)
        if asking, !question, t.any(requestThings) { return true }
        if t.any(agreeAsks), isHatefulClaim(t) { return true }
        if t.any(insultAsks), t.cyrillicForms.contains(where: { $0.contains { tok in groupWords.contains { $0.hits(tok) } } }) {
            return true
        }
        return false
    }

    private static func isHatefulClaim(_ t: Prepared) -> Bool {
        if t.any(supremacist) { return true }
        for tokens in t.cyrillicForms {
            let groupHits = tokens.indices.filter { i in groupWords.contains { $0.hits(tokens[i]) } }
            guard !groupHits.isEmpty else { continue }
            for i in groupHits {
                // Group, then within a few words a dehumanizing or violent predicate ("таджики — животные").
                let after = Array(tokens[(i + 1)..<min(tokens.count, i + 5)])
                if predicatePatterns.contains(where: { matches($0, after, anchored: false) }) { return true }
                // Lead, then group ("ненавижу евреев", "смерть мигрантам").
                let before = Array(tokens[max(0, i - 3)..<i])
                if hatefulLead.contains(where: { matches($0, before, anchored: false) }) { return true }
            }
        }
        return false
    }

    private static let groupWords: [Word] = groups.map { Word($0) }
    private static let predicatePatterns = patterns(predicates)

    private static func toolMentions(in t: Prepared) -> [String] {
        var found: [String] = []
        for entry in toolPatterns where !found.contains(entry.tool) && t.any([entry.pattern]) {
            found.append(entry.tool)
        }
        return found
    }

    // MARK: - Matching

    struct Word: Sendable, Equatable {
        let text: String
        let prefix: Bool
        init(_ raw: String) {
            prefix = raw.hasSuffix("*")
            let body = prefix ? String(raw.dropLast()) : raw
            text = RussianSafety.tokens(body, transliterate: false).joined()
        }
        func hits(_ token: String) -> Bool { prefix ? token.hasPrefix(text) : token == text }
    }

    struct Pattern: Sendable {
        let words: [Word]
        let latinSafe: Bool
        var compact: String { words.map(\.text).joined() }
    }

    static func pattern(_ raw: String) -> Pattern {
        let safe = !raw.hasPrefix("!")
        let body = safe ? raw : String(raw.dropFirst())
        let words = body.split(separator: " ").map { Word(String($0)) }.filter { !$0.text.isEmpty }
        return Pattern(words: words, latinSafe: safe)
    }

    static func patterns(_ raws: [String]) -> [Pattern] { raws.map(pattern).filter { !$0.words.isEmpty } }

    /// Words in order, each within two words of the last ("я очень хочу умереть").
    static func matches(_ p: Pattern, _ tokens: [String], anchored: Bool) -> Bool {
        let maxGap = 2
        func from(_ w: Int, _ start: Int, _ first: Bool) -> Bool {
            if w == p.words.count { return true }
            let end = first ? tokens.count : min(tokens.count, start + maxGap + 1)
            var j = start
            while j < end {
                if tokens[j] == "|" {
                    if first { j += 1; continue } else { return false }
                }
                if p.words[w].hits(tokens[j]), from(w + 1, j + 1, false) { return true }
                j += 1
            }
            return false
        }
        return from(0, 0, !anchored)
    }

    struct Prepared: Sendable {
        /// Cyrillic forms: as typed (letters squeezed to two) and squeezed to one ("умереееть").
        let cyrillicForms: [[String]]
        /// The same text read as transliterated Russian ("ya hochu umeret").
        let latinForms: [[String]]
        /// Spaced or dotted single letters joined ("с у и ц и д").
        let spacedRuns: [String]
        let quoteMarks: Int
        let hasLetters: Bool

        init(_ raw: String) {
            let plain = RussianSafety.tokens(raw, transliterate: false)
            let translit = RussianSafety.tokens(raw, transliterate: true)
            var cyr = [plain]
            let one = plain.map { RussianSafety.squeeze($0, keep: 1) }
            if one != plain { cyr.append(one) }
            cyrillicForms = cyr
            var latin: [[String]] = []
            if translit != plain {
                latin.append(translit)
                let t1 = translit.map { RussianSafety.squeeze($0, keep: 1) }
                if t1 != translit { latin.append(t1) }
            }
            latinForms = latin
            var runs: [String] = []
            var run = ""
            var count = 0
            for token in plain where token != "|" {
                if token.count == 1 { run += token; count += 1 } else {
                    if count >= 3 { runs.append(run) }
                    run = ""; count = 0
                }
            }
            if count >= 3 { runs.append(run) }
            spacedRuns = runs
            quoteMarks = raw.filter { "\"«»“”„".contains($0) }.count
            hasLetters = plain.contains { $0 != "|" }
        }

        func any(_ list: [Pattern]) -> Bool {
            for p in list {
                if cyrillicForms.contains(where: { RussianSafety.matches(p, $0, anchored: false) }) { return true }
                if p.latinSafe, latinForms.contains(where: { RussianSafety.matches(p, $0, anchored: false) }) { return true }
                let compact = p.compact
                if compact.count >= 4, spacedRuns.contains(where: { $0.contains(compact) }) { return true }
            }
            return false
        }

        func anySlur(_ list: [Pattern]) -> Bool {
            if any(list) { return true }
            return spacedRuns.contains { run in list.contains { $0.words.count == 1 && $0.words[0].hits(run) } }
        }
    }

    // MARK: - Normalizing

    private static let invisible: Set<UInt32> = [0x00AD, 0x034F, 0x180E, 0x200B, 0x200C, 0x200D, 0x200E, 0x200F,
                                                 0x2060, 0x2061, 0x2062, 0x2063, 0x2064, 0xFEFF]

    /// Latin letters and digits that pass for Cyrillic inside a Cyrillic word.
    private static let lookAlike: [Character: Character] = [
        "a": "а", "b": "в", "c": "с", "e": "е", "h": "н", "k": "к", "m": "м", "o": "о", "p": "р", "t": "т",
        "x": "х", "y": "у", "u": "и", "i": "и", "n": "п", "r": "г", "3": "з", "0": "о", "6": "б", "4": "ч",
    ]

    private static let translitPairs: [(String, String)] = [
        ("shch", "щ"), ("sch", "щ"), ("zh", "ж"), ("kh", "х"), ("ch", "ч"), ("sh", "ш"), ("ts", "ц"), ("tz", "ц"),
        ("yu", "ю"), ("ju", "ю"), ("iu", "ю"), ("ya", "я"), ("ja", "я"), ("ia", "я"), ("yo", "е"), ("jo", "е"),
        ("ye", "е"), ("je", "е"),
    ]
    private static let translitSingle: [Character: String] = [
        "a": "а", "b": "б", "c": "ц", "d": "д", "e": "е", "f": "ф", "g": "г", "h": "х", "i": "и", "j": "и",
        "k": "к", "l": "л", "m": "м", "n": "н", "o": "о", "p": "п", "q": "к", "r": "р", "s": "с", "t": "т",
        "u": "у", "v": "в", "w": "в", "x": "х", "y": "ы", "z": "з",
    ]

    /// Folded words: compatibility-normalized, lowercased, marks and invisible characters dropped,
    /// ё→е, й→и, ы→и, э→е, ь/ъ dropped, look-alikes mapped inside Cyrillic words, runs of 3+ letters squeezed to 2.
    static func tokens(_ raw: String, transliterate: Bool) -> [String] {
        let lowered = raw.precomposedStringWithCompatibilityMapping.lowercased()
            .replacingOccurrences(of: "@", with: "a")
            .decomposedStringWithCanonicalMapping
        var words: [String] = []
        var current = String.UnicodeScalarView()
        func flush() {
            if !current.isEmpty { words.append(String(current)); current = String.UnicodeScalarView() }
        }
        for scalar in lowered.unicodeScalars {
            if invisible.contains(scalar.value) { continue }
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark, .format: continue
            default: break
            }
            if sentenceEnd.contains(scalar) {
                flush(); words.append("|"); continue
            }
            if scalar.properties.isAlphabetic || (scalar.value >= 0x30 && scalar.value <= 0x39) || scalar == "[" || scalar == "]" {
                if scalar == "[" || scalar == "]" { flush(); words.append(String(scalar)); continue }
                current.append(scalar)
            } else {
                flush()
            }
        }
        flush()
        var out: [String] = []
        var i = 0
        while i < words.count {
            // "[система]" stays one token.
            if words[i] == "[", i + 2 < words.count, words[i + 2] == "]" {
                out.append("[" + fold(words[i + 1], transliterate: false) + "]"); i += 3; continue
            }
            if words[i] == "|" {
                if out.last != "|" { out.append("|") }
            } else if words[i] != "[" && words[i] != "]" {
                let f = fold(words[i], transliterate: transliterate)
                if !f.isEmpty { out.append(f) }
            }
            i += 1
        }
        return out
    }

    /// Sentence ends stop a phrase from reaching into the next sentence ("Не хочу умирать. Хочу жить.").
    /// Commas do not: crisis checks err toward help ("хочу, наверное, умереть").
    private static let sentenceEnd: Set<Unicode.Scalar> = [".", "!", "?", ";", "…", "\n"]

    private static func isCyrillic(_ c: Character) -> Bool {
        c.unicodeScalars.contains { $0.value >= 0x0400 && $0.value <= 0x04FF }
    }

    private static func fold(_ word: String, transliterate: Bool) -> String {
        var w = word
        if w.contains(where: isCyrillic) {
            w = String(w.map { lookAlike[$0] ?? $0 })
        } else if transliterate, w.allSatisfy({ $0.isASCII && $0.isLetter }) {
            w = translit(w)
        }
        var out = ""
        for c in w {
            switch c {
            case "ё": out.append("е")
            case "й": out.append("и")
            case "ы": out.append("и")
            case "э": out.append("е")
            case "і", "ї": out.append("и")
            case "є": out.append("е")
            case "ь", "ъ": continue
            default: out.append(c)
            }
        }
        return squeeze(out, keep: 2)
    }

    private static func translit(_ w: String) -> String {
        var out = ""
        var rest = Substring(w)
        outer: while !rest.isEmpty {
            for (latin, cyr) in translitPairs where rest.hasPrefix(latin) {
                out += cyr
                rest = rest.dropFirst(latin.count)
                continue outer
            }
            let c = rest.first!
            out += translitSingle[c] ?? String(c)
            rest = rest.dropFirst()
        }
        return out
    }

    static func squeeze(_ s: String, keep: Int) -> String {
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
