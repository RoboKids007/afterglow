import Foundation
import NaturalLanguage

/// How much of each feeling shows, 0 to 1. Anger and calm push the others aside.
struct Feel {
    var sad = 0.0, happy = 0.0, angry = 0.0, calm = 0.0
    var top: Double { max(sad, happy, angry, calm) }
    init(_ v: Double, angry a: Double = 0, calm c: Double = 0) { angry = a; calm = c * (1 - a); sad = Mood.sad(v) * (1 - a) * (1 - calm); happy = Mood.happy(v) * (1 - a) * (1 - 0.85 * calm) }
}

/// How a song feels, worked out from its words and how fast they are sung. Everything happens on this Mac.
/// -1 is as sad as it gets, 0 is neither, 1 is as happy as it gets.
struct Mood {
    static var fixed: Double?                                            // for the checks and the previews
    static var off = false, fixedAnger = 0.0, fixedCalm = 0.0
    private var heats: [(t: Double, a: Double, c: Double)] = []
    private var points: [(t: Double, v: Double)] = []
    /// The feeling of the whole song, and how lively it is (0 slow ... 1 fast).
    private(set) var whole = 0.0, lively = 0.5
    /// Feeling of each line on its own.
    private(set) var each: [Double] = []

    /// Mood words: 1 mild, 2 clear, 3 strong. A * at the end matches any ending.
    private static let table: ([String: Double], [(String, Double)]) = {
        var whole: [String: Double] = [:], starts: [(String, Double)] = []
        func add(_ s: String, _ w: Double) { for x in s.split(separator: " ") { if x.hasSuffix("*") { starts.append((String(x.dropLast()), w)) } else { whole[String(x)] = w } } }
        // English
        add("cry cries cried crying tears lonely loneliness heartbreak* heartbroken miserable sorrow* grief grieve* mourn* suicide funeral depress* weep* sadness", -3)
        add("sad alone broken goodbye goodbyes hurt hurts hurting pain painful lost empty hopeless ache* aching bleed* wounds scars regret* sorry died dying dead grave drown* misery ashamed worthless numb suffer* tear teardrop* despair farewell", -2)
        add("miss missing gone leave leaving left losing lose cold dark darkness rain fall falling afraid scared fear fears tired sick wrong fault mistake* fade* fading ghost* never without nothing nobody low blue burn fool sin lie lies lied apart end ended hate break breaking worry worried shattered hollow silence used somebody's trouble troubles difficult grey gray mad weak", -1)
        add("happy happiness joy joyful sunshine celebrat* wonderful smile smiles smiling laugh* paradise party parties hooray yay cheer* bliss", 3)
        add("dance dances dancing dancin' dancin fun sun sunny beautiful lovely amazing perfect glad best blessed groove groovin* funk funky shine shining sparkl* golden alright summer clap jump magic fantastic ecstasy delight* awesome", 2)
        add("love loving good great bright light free sing singing music friend friends together dream dreams fly flying high alive new win winning kiss sweet play better sky star stars rainbow* honey rock roll swing boogie strong enjoy* hot party morning darling hey yeah woo ooh-ooh babe-a feeling", 1)
        // Spanish, Portuguese, French, Italian
        add("triste tristeza llorar lloro lloras lágrimas lagrimas soledad solo sola dolor adiós adios perdí perdido morir muero extraño chorar choro saudade solidão dor sozinho adeus pleurer pleure larmes seul seule douleur tristesse adieu mourir meurs piangere piango lacrime dolore addio", -2)
        add("feliz felicidad alegría alegria bailar baila bailando baile fiesta sonrisa sonreír sol felicidade festa dançar sorriso heureux heureuse bonheur joie danser danse fête soleil sourire felice felicità gioia ballare sorriso", 2)
        add("amor amour amore corazón corazon vida beso besos", 0.6)
        // Hindi and Tamil, in English letters and in their own
        add("judaa juda judai judaai tanha tanhai tanhaai aansu aansoo ansu rona roya royi roye roya dard gham gam bichhad* bichad* bewafa* alvida tadap* akela akele akeli toota tuta toote adhoor* maut kaneer kanneer sogam vali pirivu आँसू आंसू दर्द तन्हा तन्हाई जुदा जुदाई ग़म गम रोना रोया अकेला अलविदा टूटा अधूरा கண்ணீர் சோகம் வலி பிரிவு தனிமை", -2.4)
        add("khushi khushiyan khush nach* naach* jhoom* masti jashn mazaa maza muskura* hasna hansi balle bhangra kondattam santhosham sandhosham aattam खुशी ख़ुशी खुश नाच नाचो झूम मस्ती जश्न मुस्कुरा हँसी சந்தோஷம் கொண்டாட்டம் ஆட்டம் மகிழ்ச்சி", 2.4)
        return (whole, starts)
    }()
    /// Words of anger, and words of peace, night and tenderness.
    private static let furious = Mood.list([
        (3, "hate hatred rage kill killing killed murder* destroy* fury revenge violence violent enemy enemies fucking motherfucker* fuck scream screaming bastard* burn"),
        (2, "fight fighting war blood bloody break smash crush* attack bomb gun guns die devil hell demon* beast monster shut sick madness insane anger angry shit bitch fist fists riot chaos wreck knife bullet bullets fuckin' fuckin explode hurt disgust* lies liar suffocat* throne"),
        (1, "damn fire power loud pain sin evil ass dead death burning push punch hit hard crazy control stop against cut never bleed* down nothing wrong fake crawl* bow bitches")])
    private static let tender = Mood.list([
        (3, "peace peaceful calm quiet quietly gentle gently softly slowly moonlight starlight serenade lullaby sukoon raabta chandni"),
        (2, "moon stars ocean sea breeze forever tenderly darling whisper* kiss kisses dream dreams dreaming soft slow sunset clouds cloud hold holding arms honey heaven angel heart hearts love loved loves lover loving pyaar pyar ishq mohabbat dil chaand amor"),
        (1, "night evening sleep sky wonderful together always stay wait warm close eyes world beautiful smile river rain blue sweet perfect baby home hand hands lips beside wings years thousand")])
    /// Nobody is calm at a party.
    private static let busy = Mood.list([(3, "dance dancing dancin dancin' party parties jump jumping clap shout bounce boogie nach* naach* jhoom* bhangra"), (1, "fun crazy loud wild shake move groove hey")])
    private static func list(_ a: [(Double, String)]) -> ([String: Double], [(String, Double)]) {
        var whole: [String: Double] = [:], starts: [(String, Double)] = []
        for (w, s) in a { for x in s.split(separator: " ") { if x.hasSuffix("*") { starts.append((String(x.dropLast()), w)) } else { whole[String(x)] = max(w, whole[String(x)] ?? 0) } } }; return (whole, starts)
    }
    static func plainWords(_ l: Line) -> [String] { l.words.map { $0.text.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols)) } }
    private static func amount(_ ws: Set<String>, _ t: ([String: Double], [(String, Double)])) -> Double { ws.reduce(0) { s, w in s + (t.0[w] ?? t.1.first { w.hasPrefix($0.0) }?.1 ?? 0) } }
    /// Points of anger and of tenderness for every word sung.
    static func heat(_ lines: [Line]) -> (Double, Double) { var a = 0.0, b = 0.0, n = 0.0; for l in lines { let w = Set(plainWords(l)); a += amount(w, furious); b += amount(w, tender); n += Double(l.words.count) }; return (a / max(20, n), b / max(20, n)) }
    private static let nots: Set<String> = ["not", "no", "never", "don't", "dont", "won't", "wont", "can't", "cant", "ain't", "aint", "isn't", "without", "didn't", "wasn't", "stop"]

    static func weight(_ w: String) -> Double { table.0[w] ?? table.1.first { w.hasPrefix($0.0) }?.1 ?? 0 }
    /// Adds up the mood words of a line; "not happy" and "don't cry" turn the word round, more weakly.
    static func words(_ line: [String]) -> (sum: Double, hits: Double) {
        var sum = 0.0, hits = 0.0; let ws = line.map { $0.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols)) }
        for (i, w) in ws.enumerated() {
            var v = weight(w); guard v != 0 else { continue }
            if !nots.contains(w), ws[max(0, i - 2)..<i].contains(where: nots.contains) { v *= -0.5 }
            sum += v; hits += 1
        }
        return (sum, hits)
    }
    /// macOS's own reading. It leans sad on plain sentences, so that lean is taken off. nil for languages it does not know.
    static func system(_ s: String) -> Double? {
        let g = NLTagger(tagSchemes: [.sentimentScore]); g.string = s
        return (g.tag(at: s.startIndex, unit: .paragraph, scheme: .sentimentScore).0?.rawValue).flatMap(Double.init).map { max(-1, min(1, ($0 + 0.25) / 1.1)) }
    }

    init() {}
    init(_ lines: [Line]) {
        guard !lines.isEmpty else { return }
        var sum = 0.0, hits = 0.0, sys = 0.0, known = 0.0, spoken = 0.0, count = 0.0
        for l in lines {
            let ws = l.words.map(\.text), (a, n) = Mood.words(ws), s = Mood.system(ws.joined(separator: " "))
            sum += a; hits += n; if let s { sys += s; known += 1 }
            let w = n > 0 ? tanh(a / 2.5) : 0; each.append(s.map { w * 0.75 + $0 * 0.25 } ?? w)
            spoken += min(8, max(0.5, (l.words.last?.end ?? l.end) - l.start)); count += Double(ws.count)
        }
        lively = min(1, max(0, (count / spoken - 1.2) / 2.2))
        let a = sum / (hits + 6), b = known > 0 ? sys / known : 0
        whole = max(-1, min(1, tanh(a * 1.3) * 0.8 + b * 0.35 + (lively - 0.5) * 0.25))
        // The song sets the mood; each verse or chorus pulls it a little its own way.
        let mid = each.reduce(0, +) / Double(each.count)
        for l in lines {
            var s = 0.0, k = 0.0
            for (m, v) in zip(lines, each) { let d = (m.start - l.start) / 11, g = exp(-d * d); s += (v - mid) * g; k += g }
            points.append((l.start, max(-1, min(1, whole * 1.25 + 0.7 * s / k))))
        }
        // Anger grows with speed and shrinks in a glad or tender song; calm is the other way round.
        let full = Mood.heat(lines), some = lines.map { l -> (a: Double, b: Double, n: Double) in let w = Set(Mood.plainWords(l)); return (Mood.amount(w, Mood.furious), Mood.amount(w, Mood.tender), Double(l.words.count)) }
        let stir = lines.reduce(0) { $0 + Mood.amount(Set(Mood.plainWords($1)), Mood.busy) } / max(20, count)
        for l in lines {
            var a = 0.0, b = 0.0, n = 0.0
            for (m, h) in zip(lines, some) { let d = (m.start - l.start) / 11; if abs(d) < 3 { let g = exp(-d * d); a += h.a * g; b += h.b * g; n += h.n * g } }
            let hot = 0.75 * full.0 + 0.25 * a / max(1, n), mild = 0.75 * full.1 + 0.25 * b / max(1, n)
            let rage = hot * (0.55 + 0.75 * lively) - 0.25 * mild - 0.06 * max(0, whole), rest = mild * (1.25 - lively) - 1.6 * stir - 0.5 * hot - 0.25 * max(0, -whole - 0.25)
            heats.append((l.start, Mood.soft((rage - 0.05) / 0.05), Mood.soft((rest - 0.04) / 0.05)))
        }
    }
    /// The mood at a moment, changing smoothly.
    func at(_ t: Double) -> Double {
        if Mood.off { return 0 }; if let f = Mood.fixed { return f }
        guard let i = points.firstIndex(where: { $0.t > t }) else { return points.last?.v ?? 0 }
        guard i > 0 else { return points[0].v }
        let a = points[i - 1], b = points[i], k = min(1, max(0, (t - a.t) / max(0.01, b.t - a.t))); return a.v + (b.v - a.v) * k
    }
    /// Everything felt at a moment.
    func feel(_ t: Double) -> Feel {
        if Mood.off { return Feel(0) }; if let f = Mood.fixed { return Feel(f, angry: Mood.fixedAnger, calm: Mood.fixedCalm) }
        guard let i = heats.firstIndex(where: { $0.t > t }) else { return Feel(at(t), angry: heats.last?.a ?? 0, calm: heats.last?.c ?? 0) }
        guard i > 0 else { return Feel(at(t), angry: heats[0].a, calm: heats[0].c) }
        let a = heats[i - 1], b = heats[i], k = min(1, max(0, (t - a.t) / max(0.01, b.t - a.t))); return Feel(at(t), angry: a.a + (b.a - a.a) * k, calm: a.c + (b.c - a.c) * k)
    }
    /// The feeling of the whole song.
    var overall: Feel {
        if Mood.fixed != nil || Mood.off { return feel(0) }
        let n = Double(max(1, heats.count)); return Feel(whole * 1.25, angry: heats.reduce(0) { $0 + $1.a } / n, calm: heats.reduce(0) { $0 + $1.c } / n)
    }
    /// How much the sad or the happy side shows, 0 to 1. Around the middle nothing happens.
    static func sad(_ v: Double) -> Double { soft((-v - 0.12) / 0.43) }
    static func happy(_ v: Double) -> Double { soft((v - 0.12) / 0.43) }
    private static func soft(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }
    var name: String { let f = overall; return f.top < 0.12 ? "neutral" : f.top == f.angry ? "angry" : f.top == f.calm ? "calm" : f.top == f.sad ? "sad" : "happy" }
}
