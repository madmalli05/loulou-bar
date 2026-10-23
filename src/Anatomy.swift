import Cocoa

// ===========================================================================
// Anatomy: "Journeys through the body", on the whole Touch Bar (placement 1, opened from the Explore menu).
//
// The bar is 33 times wider than it is tall: no room for a standing body, but plenty for a PATHWAY, and the body's
// pathways are linear. So the mode is a set of journeys. The home screen: a little body lying face up on an exam
// table at the left (the mini map; head at the left, so her LEFT side is the TOP of the bar), and a tile per journey.
// A journey: a traveller (a red cell, a bolus, an O₂ molecule, an impulse, a drop of filtrate, a photon, a sound, a
// motor signal) goes stop by stop along the route. Each stop lights its part of a textbook diagram drawn at the bar's
// height, with its NAME and ONE fact beside it. A tap anywhere (but ‹) = the next stop: the traveller glides there in
// 0.6 s and the strip slides so the stop sits at the left of the scene, its words beside it. The whole route is a thin
// line of dots along the bottom; the mini map shows where in the body she is. After the last stop: "Journey complete
// ✓" and the route in short. ‹ in a journey = back to the tiles; ‹ on the tiles = onExit.
//
//   Anatomy.swift          the content (every journey, stop, fact) and AnatomyModel: pure state + timeline, no clock
//   AnatomyArt.swift       the strip's layout for a width, and drawing: the tiles, the mini map, the traveller, words
//   AnatomyDiagrams.swift  the textbook diagrams (heart, gut, airways, cord, nephron, eye, ear...), one part lit
//   AnatomyView.swift      AnatomyView, the NSButton on the bar (BarGame)
//
// Content rules (she is a medical student): textbook structures in textbook order, one standard fact per stop, numbers
// only where they are the standard teaching, no clinical advice, every fact <= 60 characters (the harness measures
// every name and fact against its room at 572 and 988 pt). Diagrams keep real left/right: frontal views show the
// patient's right on the viewer's left, so a route may run right-to-left inside a diagram (the stomach) and that is
// kept rather than mirrored.
// ===========================================================================

/// Where on the mini map's body a stop is. u runs along the body (0 the top of the head, 1 the soles); v across it,
/// in shoulder half-widths, + toward the patient's LEFT (the top of the bar: she lies face up, head at the left).
struct BodySpot: Equatable {
    var u: CGFloat
    var v: CGFloat

    static let brain      = BodySpot(u: 0.055, v: 0)
    static let occipital  = BodySpot(u: 0.030, v: 0.10)
    static let eye        = BodySpot(u: 0.072, v: -0.17)
    static let ear        = BodySpot(u: 0.070, v: -0.44)
    static let nose       = BodySpot(u: 0.090, v: 0)
    static let mouth      = BodySpot(u: 0.112, v: 0)
    static let throat     = BodySpot(u: 0.150, v: 0)
    static let larynx     = BodySpot(u: 0.160, v: 0)
    static let trachea    = BodySpot(u: 0.200, v: 0)
    static let bronchi    = BodySpot(u: 0.235, v: 0)
    static let rightLung  = BodySpot(u: 0.265, v: -0.42)
    static let leftLung   = BodySpot(u: 0.265, v: 0.42)
    static let heart      = BodySpot(u: 0.275, v: 0.12)
    static let venaCava   = BodySpot(u: 0.255, v: -0.12)
    static let aorta      = BodySpot(u: 0.235, v: 0.06)
    static let oesophagus = BodySpot(u: 0.250, v: 0.02)
    static let stomach    = BodySpot(u: 0.345, v: 0.34)
    static let pylorus    = BodySpot(u: 0.370, v: -0.10)
    static let duodenum   = BodySpot(u: 0.385, v: -0.24)
    static let jejunum    = BodySpot(u: 0.420, v: 0.20)
    static let ileum      = BodySpot(u: 0.470, v: -0.16)
    static let caecum     = BodySpot(u: 0.495, v: -0.40)
    static let ascending  = BodySpot(u: 0.445, v: -0.46)
    static let transverse = BodySpot(u: 0.395, v: 0.00)
    static let descending = BodySpot(u: 0.445, v: 0.47)
    static let sigmoid    = BodySpot(u: 0.505, v: 0.24)
    static let rectum     = BodySpot(u: 0.525, v: 0)
    static let anus       = BodySpot(u: 0.545, v: 0)
    static let kidney     = BodySpot(u: 0.385, v: 0.30)
    static let ureter     = BodySpot(u: 0.450, v: 0.22)
    static let bladder    = BodySpot(u: 0.520, v: 0)
    static let lumbarCord = BodySpot(u: 0.370, v: 0)     // the L2–L4 segments lie near the T12–L1 vertebrae
    static let cervicalCord = BodySpot(u: 0.170, v: 0)
    static let thigh      = BodySpot(u: 0.640, v: -0.27)
    static let knee       = BodySpot(u: 0.735, v: -0.25)
    static let foot       = BodySpot(u: 0.960, v: -0.28)
    static let calf       = BodySpot(u: 0.830, v: -0.25)
    static let hand       = BodySpot(u: 0.600, v: 0.92)
    static let forearm    = BodySpot(u: 0.470, v: 0.95)
}

/// What the traveller looks like at a stop (it changes on the way: the red cell turns red in the lungs).
enum TravellerLook: Equatable {
    case bloodBlue, bloodRed       // a red cell, deoxygenated (textbook blue) / oxygenated
    case bolus, chyme, stool       // what she swallowed, on its way
    case oxygen, oxygenInBlood     // an O₂ molecule; at the end, riding a red cell
    case impulse                   // a nerve impulse
    case filtrate, urine           // a drop of filtrate; urine from the collecting duct on
    case photon, signal            // light, then the electrical signal it becomes
    case sound                     // a sound wave (a signal after the hair cells)
}

/// The textbook drawings a stop can sit in (AnatomyDiagrams draws them; each has numbered parts that light up).
enum Diagram: String, CaseIterable {
    case heart, alveolus, arteries, capillaries, veins
    case head, oesophagus, stomach, smallBowel, colon, analCanal
    case airways, acinus
    case legBent, legKick, cord, nmj
    case nephron, kidney, bladder
    case eye, retina, visualPath
    case outerEar, middleEar, cochlea, auditoryPath
    case motorPath
}

// The parts of each diagram (the raw value is what a stop lights).
enum HeartPart: Int { case cavae, ra, tv, rv, pv, pt, pvs, la, mv, lv, av, aorta }
enum AlveolusPart: Int { case capillary, alveolus }
enum VesselPart: Int { case vessel }
enum HeadPart: Int { case nasal, mouth, pharynx, larynx }
enum TubePart: Int { case tube }
enum StomachPart: Int { case stomach, pylorus, duodenum }
enum BowelPart: Int { case jejunum, ileum }
enum ColonPart: Int { case icv, caecum, ascending, transverse, descending, sigmoid, rectum }
enum AirwayPart: Int { case trachea, main, lobar, segmental }
enum AcinusPart: Int { case bronchiole, terminal, respiratory, duct, alveoli }
enum LegPart: Int { case tendon, spindle, quadriceps }
enum CordPart: Int { case afferent, drg, synapse, motorNeuron, ventralRoot, nerve, lateralTract, anteriorHorn }
enum NMJPart: Int { case axon, junction, muscle }
enum NephronPart: Int { case afferent, glomerulus, capsule, pct, descending, loop, tal, dct, collecting }
enum KidneyPart: Int { case calyx, pelvis, ureter }
enum EyePart: Int { case cornea, aqueous, pupil, lens, vitreous }
enum RetinaPart: Int { case inner, photoreceptors, ganglion }
enum VisualPart: Int { case nerve, chiasm, tract, lgn, radiation, cortex }
enum OuterEarPart: Int { case auricle, canal }
enum MiddleEarPart: Int { case drum, malleus, incus, stapes, ovalWindow }
enum CochleaPart: Int { case spiral, basilar, hairCells }
enum AuditoryPart: Int { case nerve, nuclei, olive, colliculus, mgn, cortex }
enum MotorPart: Int { case cortex, corona, capsule, peduncle, pons, pyramid, decussation }

struct AnatomyStop: Equatable {
    let name: String
    /// The stop in the recap at the end ("RA", "Tricuspid"...).
    let short: String
    /// One textbook fact, at most ~60 characters.
    let fact: String
    let diagram: Diagram
    /// Which part of the diagram lights up (and where the traveller sits).
    let part: Int
    let spot: BodySpot
    let look: TravellerLook
}

struct AnatomyJourney {
    let key: String
    let title: String
    /// Its tile's name when the tile is narrow.
    let shortTitle: String
    let emoji: String
    let tint: NSColor
    let stops: [AnatomyStop]
    /// The route goes round (circulation): the recap ends back at the start.
    let loops: Bool

    /// Runs of consecutive stops in the same diagram: each run is drawn once, and the traveller moves inside it.
    var groups: [Range<Int>] {
        var out: [Range<Int>] = []
        var start = 0
        for i in 1...stops.count where i == stops.count || stops[i].diagram != stops[start].diagram {
            out.append(start..<i)
            start = i
        }
        return out
    }

    func group(of stop: Int) -> Int { groups.firstIndex { $0.contains(stop) } ?? 0 }

    /// The whole route in short, for the end.
    var recap: String {
        stops.map(\.short).joined(separator: " → ") + (loops ? " → ↺" : "")
    }
}

private func S<P: RawRepresentable>(_ name: String, _ short: String, _ fact: String, _ d: Diagram, _ part: P,
                                    _ spot: BodySpot, _ look: TravellerLook) -> AnatomyStop where P.RawValue == Int {
    AnatomyStop(name: name, short: short, fact: fact, diagram: d, part: part.rawValue, spot: spot, look: look)
}

// MARK: - The journeys

enum AnatomyContent {

    static let circulation = AnatomyJourney(
        key: "circulation", title: "Circulation", shortTitle: "Blood", emoji: "🩸",
        tint: NSColor(srgbRed: 1.00, green: 0.30, blue: 0.36, alpha: 1),
        stops: [
            S("Venae cavae", "Venae cavae", "SVC and IVC return deoxygenated blood to the RA",
              .heart, HeartPart.cavae, .venaCava, .bloodBlue),
            S("Right atrium", "RA", "Its wall holds the SA node, the heart's pacemaker",
              .heart, HeartPart.ra, .heart, .bloodBlue),
            S("Tricuspid valve", "Tricuspid", "Three cusps, tethered by chordae tendineae",
              .heart, HeartPart.tv, .heart, .bloodBlue),
            S("Right ventricle", "RV", "Thinner wall: it pumps only to the low-pressure lungs",
              .heart, HeartPart.rv, .heart, .bloodBlue),
            S("Pulmonary valve", "Pulm. valve", "A semilunar valve: three cusps, no chordae",
              .heart, HeartPart.pv, .heart, .bloodBlue),
            S("Pulmonary trunk & arteries", "Pulm. arteries", "Arteries with deoxygenated blood: away from the heart",
              .heart, HeartPart.pt, .bronchi, .bloodBlue),
            S("Pulmonary capillaries", "Lungs", "O₂ diffuses in, CO₂ out: the blood turns bright red",
              .alveolus, AlveolusPart.capillary, .leftLung, .bloodRed),
            S("Pulmonary veins", "Pulm. veins", "Usually four; they bring oxygenated blood to the LA",
              .heart, HeartPart.pvs, .heart, .bloodRed),
            S("Left atrium", "LA", "The most posterior chamber, just in front of the oesophagus",
              .heart, HeartPart.la, .heart, .bloodRed),
            S("Mitral valve", "Mitral", "Two cusps; chordae stop them everting in systole",
              .heart, HeartPart.mv, .heart, .bloodRed),
            S("Left ventricle", "LV", "Thickest wall: it pumps blood to the whole body",
              .heart, HeartPart.lv, .heart, .bloodRed),
            S("Aortic valve", "Aortic valve", "The coronary arteries arise just above its cusps",
              .heart, HeartPart.av, .heart, .bloodRed),
            S("Aorta", "Aorta", "Largest artery; its arch gives off three big branches",
              .heart, HeartPart.aorta, .aorta, .bloodRed),
            S("Arteries & arterioles", "Arterioles", "Arterioles set most of the resistance to flow",
              .arteries, VesselPart.vessel, .thigh, .bloodRed),
            S("Capillaries", "Capillaries", "One cell thick: O₂ leaves for the tissues, CO₂ comes in",
              .capillaries, VesselPart.vessel, .foot, .bloodBlue),
            S("Venules & veins", "Veins", "Low pressure; valves keep blood flowing to the heart",
              .veins, VesselPart.vessel, .calf, .bloodBlue),
        ],
        loops: true)

    static let digestion = AnatomyJourney(
        key: "digestion", title: "Digestion", shortTitle: "Gut", emoji: "🍔",
        tint: NSColor(srgbRed: 1.00, green: 0.62, blue: 0.28, alpha: 1),
        stops: [
            S("Mouth", "Mouth", "Chewing and salivary amylase start digesting starch",
              .head, HeadPart.mouth, .mouth, .bolus),
            S("Pharynx", "Pharynx", "The epiglottis folds down over the larynx as you swallow",
              .head, HeadPart.pharynx, .throat, .bolus),
            S("Oesophagus", "Oesophagus", "Peristalsis pushes the bolus down to the stomach",
              .oesophagus, TubePart.tube, .oesophagus, .bolus),
            S("Stomach", "Stomach", "Acid and pepsin begin protein digestion: food → chyme",
              .stomach, StomachPart.stomach, .stomach, .chyme),
            S("Pylorus", "Pylorus", "The pyloric sphincter lets chyme out in small squirts",
              .stomach, StomachPart.pylorus, .pylorus, .chyme),
            S("Duodenum", "Duodenum", "Bile and pancreatic juice enter at the major papilla",
              .stomach, StomachPart.duodenum, .duodenum, .chyme),
            S("Jejunum", "Jejunum", "Most nutrient absorption happens here: tall villi",
              .smallBowel, BowelPart.jejunum, .jejunum, .chyme),
            S("Ileum", "Ileum", "The terminal ileum absorbs vitamin B₁₂ and bile salts",
              .smallBowel, BowelPart.ileum, .ileum, .chyme),
            S("Ileocaecal valve", "IC valve", "Stops colon contents flowing back into the ileum",
              .colon, ColonPart.icv, .caecum, .chyme),
            S("Caecum", "Caecum", "A blind pouch: the appendix hangs from it",
              .colon, ColonPart.caecum, .caecum, .chyme),
            S("Ascending colon", "Ascending", "Climbs the right side, absorbing water and salt",
              .colon, ColonPart.ascending, .ascending, .stool),
            S("Transverse colon", "Transverse", "Hangs on its own mesentery, so it moves freely",
              .colon, ColonPart.transverse, .transverse, .stool),
            S("Descending colon", "Descending", "Runs down the left side; the stool firms up",
              .colon, ColonPart.descending, .descending, .stool),
            S("Sigmoid colon", "Sigmoid", "S-shaped; it holds stool until a mass movement",
              .colon, ColonPart.sigmoid, .sigmoid, .stool),
            S("Rectum", "Rectum", "Stretch receptors in its wall bring the urge to go",
              .colon, ColonPart.rectum, .rectum, .stool),
            S("Anal canal", "Anus", "Internal sphincter: involuntary; external: voluntary",
              .analCanal, TubePart.tube, .anus, .stool),
        ],
        loops: false)

    static let breathing = AnatomyJourney(
        key: "breathing", title: "Breathing", shortTitle: "Air", emoji: "💨",
        tint: NSColor(srgbRed: 0.40, green: 0.80, blue: 1.00, alpha: 1),
        stops: [
            S("Nasal cavity", "Nose", "Conchae warm, humidify and filter the air",
              .head, HeadPart.nasal, .nose, .oxygen),
            S("Pharynx", "Pharynx", "Air passes the naso-, oro- and laryngopharynx",
              .head, HeadPart.pharynx, .throat, .oxygen),
            S("Larynx", "Larynx", "The voice box: vocal folds, guarded by the epiglottis",
              .head, HeadPart.larynx, .larynx, .oxygen),
            S("Trachea", "Trachea", "C-shaped cartilage rings hold it open; gap at the back",
              .airways, AirwayPart.trachea, .trachea, .oxygen),
            S("Main bronchi", "Main bronchi", "The right is wider, shorter and more vertical",
              .airways, AirwayPart.main, .bronchi, .oxygen),
            S("Lobar bronchi", "Lobar", "Three on the right, two on the left: one per lobe",
              .airways, AirwayPart.lobar, .rightLung, .oxygen),
            S("Segmental bronchi", "Segmental", "Each supplies one bronchopulmonary segment",
              .airways, AirwayPart.segmental, .rightLung, .oxygen),
            S("Bronchioles", "Bronchioles", "No cartilage; smooth muscle sets their width",
              .acinus, AcinusPart.bronchiole, .rightLung, .oxygen),
            S("Terminal bronchioles", "Terminal", "The last purely conducting airways",
              .acinus, AcinusPart.terminal, .rightLung, .oxygen),
            S("Respiratory bronchioles", "Respiratory", "Alveoli bud from their walls: gas exchange begins",
              .acinus, AcinusPart.respiratory, .rightLung, .oxygen),
            S("Alveolar ducts", "Ducts", "Corridors whose walls are almost all alveoli",
              .acinus, AcinusPart.duct, .rightLung, .oxygen),
            S("Alveoli", "Alveoli", "Type I cells for exchange; type II make surfactant",
              .acinus, AcinusPart.alveoli, .rightLung, .oxygen),
            S("Pulmonary capillary", "Blood", "O₂ crosses into the blood and binds haemoglobin",
              .alveolus, AlveolusPart.capillary, .rightLung, .oxygenInBlood),
        ],
        loops: false)

    static let reflex = AnatomyJourney(
        key: "reflex", title: "Reflex arc", shortTitle: "Reflex", emoji: "⚡",
        tint: NSColor(srgbRed: 1.00, green: 0.84, blue: 0.30, alpha: 1),
        stops: [
            S("Patellar tendon", "Tendon tap", "A tap on the tendon briefly stretches the quadriceps",
              .legBent, LegPart.tendon, .knee, .impulse),
            S("Muscle spindle", "Spindle", "Stretch receptors in the muscle fire as it lengthens",
              .legBent, LegPart.spindle, .thigh, .impulse),
            S("Ia afferent fibre", "Ia afferent", "Fast, thick, myelinated sensory fibre in the femoral nerve",
              .cord, CordPart.afferent, .thigh, .impulse),
            S("Dorsal root ganglion", "DRG", "Holds the sensory neuron's cell body (pseudounipolar)",
              .cord, CordPart.drg, .lumbarCord, .impulse),
            S("Spinal cord, L2–L4", "Cord L2–L4", "One synapse straight onto the motor neuron: monosynaptic",
              .cord, CordPart.synapse, .lumbarCord, .impulse),
            S("Alpha motor neuron", "α motor neuron", "Its cell body sits in the ventral (anterior) horn",
              .cord, CordPart.motorNeuron, .lumbarCord, .impulse),
            S("Ventral root", "Ventral root", "Motor axons leave the spinal cord here",
              .cord, CordPart.ventralRoot, .lumbarCord, .impulse),
            S("Femoral nerve", "Femoral nerve", "Carries the motor signal to the quadriceps (L2–L4)",
              .cord, CordPart.nerve, .thigh, .impulse),
            S("Neuromuscular junction", "NMJ", "Acetylcholine acts on nicotinic receptors",
              .nmj, NMJPart.junction, .thigh, .impulse),
            S("Quadriceps contracts", "Kick!", "Knee extends; hamstrings relax (reciprocal inhibition)",
              .legKick, LegPart.quadriceps, .knee, .impulse),
        ],
        loops: false)

    static let nephron = AnatomyJourney(
        key: "nephron", title: "The nephron", shortTitle: "Kidney", emoji: "💧",
        tint: NSColor(srgbRed: 0.30, green: 0.88, blue: 0.82, alpha: 1),
        stops: [
            S("Afferent arteriole", "Afferent art.", "Brings blood into the glomerulus",
              .nephron, NephronPart.afferent, .kidney, .filtrate),
            S("Glomerulus", "Glomerulus", "Blood pressure pushes fluid out of its capillaries",
              .nephron, NephronPart.glomerulus, .kidney, .filtrate),
            S("Bowman's capsule", "Bowman's", "Catches the filtrate: plasma without its big proteins",
              .nephron, NephronPart.capsule, .kidney, .filtrate),
            S("Proximal convoluted tubule", "PCT", "Takes back most salt and water, and normally all glucose",
              .nephron, NephronPart.pct, .kidney, .filtrate),
            S("Descending limb", "Descending", "Water leaves: permeable to water, not to salt",
              .nephron, NephronPart.descending, .kidney, .filtrate),
            S("Loop of Henle", "Loop", "A hairpin deep in the medulla: countercurrent multiplier",
              .nephron, NephronPart.loop, .kidney, .filtrate),
            S("Thick ascending limb", "TAL", "Pumps salt out (NKCC2), but water can't follow",
              .nephron, NephronPart.tal, .kidney, .filtrate),
            S("Distal convoluted tubule", "DCT", "Fine-tunes Na⁺ and Ca²⁺; PTH boosts Ca²⁺ uptake here",
              .nephron, NephronPart.dct, .kidney, .filtrate),
            S("Collecting duct", "Collecting duct", "ADH adds aquaporin-2 channels: more water reabsorbed",
              .nephron, NephronPart.collecting, .kidney, .urine),
            S("Minor calyx", "Calyx", "Urine drips from a renal papilla into a minor calyx",
              .kidney, KidneyPart.calyx, .kidney, .urine),
            S("Renal pelvis", "Pelvis", "The calyces merge into this funnel at the hilum",
              .kidney, KidneyPart.pelvis, .kidney, .urine),
            S("Ureter", "Ureter", "Peristalsis carries urine down to the bladder",
              .kidney, KidneyPart.ureter, .ureter, .urine),
            S("Bladder", "Bladder", "Stores urine; the detrusor muscle contracts to empty it",
              .bladder, TubePart.tube, .bladder, .urine),
        ],
        loops: false)

    static let vision = AnatomyJourney(
        key: "vision", title: "Vision", shortTitle: "Eye", emoji: "👁️",
        tint: NSColor(srgbRed: 0.72, green: 0.56, blue: 1.00, alpha: 1),
        stops: [
            S("Cornea", "Cornea", "Does about two-thirds of the eye's focusing",
              .eye, EyePart.cornea, .eye, .photon),
            S("Aqueous humour", "Aqueous", "Made by the ciliary body; drains via Schlemm's canal",
              .eye, EyePart.aqueous, .eye, .photon),
            S("Pupil", "Pupil", "The iris narrows it in bright light",
              .eye, EyePart.pupil, .eye, .photon),
            S("Lens", "Lens", "Rounds up to focus on near things (accommodation)",
              .eye, EyePart.lens, .eye, .photon),
            S("Vitreous humour", "Vitreous", "A clear gel that fills the back of the eye",
              .eye, EyePart.vitreous, .eye, .photon),
            S("Retina", "Retina", "Light crosses its inner layers to reach the rods and cones",
              .retina, RetinaPart.inner, .eye, .photon),
            S("Rods and cones", "Rods & cones", "Rods: dim light; cones: colour and fine detail",
              .retina, RetinaPart.photoreceptors, .eye, .signal),
            S("Bipolar & ganglion cells", "Ganglion cells", "Pass the signal on; ganglion axons form the optic nerve",
              .retina, RetinaPart.ganglion, .eye, .signal),
            S("Optic nerve", "Optic nerve", "Leaves at the optic disc: the blind spot",
              .visualPath, VisualPart.nerve, .eye, .signal),
            S("Optic chiasm", "Chiasm", "Nasal fibres cross; temporal fibres stay on their side",
              .visualPath, VisualPart.chiasm, .brain, .signal),
            S("Optic tract", "Optic tract", "Carries the opposite visual field from both eyes",
              .visualPath, VisualPart.tract, .brain, .signal),
            S("Lateral geniculate nucleus", "LGN", "Six-layered relay in the thalamus",
              .visualPath, VisualPart.lgn, .brain, .signal),
            S("Optic radiation", "Radiation", "Meyer's loop sweeps through the temporal lobe",
              .visualPath, VisualPart.radiation, .brain, .signal),
            S("Primary visual cortex", "V1", "V1, around the calcarine sulcus of the occipital lobe",
              .visualPath, VisualPart.cortex, .occipital, .signal),
        ],
        loops: false)

    static let hearing = AnatomyJourney(
        key: "hearing", title: "Hearing", shortTitle: "Ear", emoji: "🦻",
        tint: NSColor(srgbRed: 1.00, green: 0.50, blue: 0.78, alpha: 1),
        stops: [
            S("Auricle", "Auricle", "Funnels sound in; its folds help locate it",
              .outerEar, OuterEarPart.auricle, .ear, .sound),
            S("External acoustic meatus", "Ear canal", "Lined with glands that make earwax (cerumen)",
              .outerEar, OuterEarPart.canal, .ear, .sound),
            S("Tympanic membrane", "Eardrum", "The eardrum vibrates; the malleus is fixed to it",
              .middleEar, MiddleEarPart.drum, .ear, .sound),
            S("Malleus", "Malleus", "The hammer: first of the three ossicles",
              .middleEar, MiddleEarPart.malleus, .ear, .sound),
            S("Incus", "Incus", "The anvil: links the malleus to the stapes",
              .middleEar, MiddleEarPart.incus, .ear, .sound),
            S("Stapes", "Stapes", "The smallest bone in the body: the stirrup",
              .middleEar, MiddleEarPart.stapes, .ear, .sound),
            S("Oval window", "Oval window", "The stapes footplate rocks the inner ear's fluid here",
              .middleEar, MiddleEarPart.ovalWindow, .ear, .sound),
            S("Cochlea", "Cochlea", "A fluid-filled spiral of about two and a half turns",
              .cochlea, CochleaPart.spiral, .ear, .sound),
            S("Basilar membrane", "Basilar memb.", "High pitches peak near the base, low near the apex",
              .cochlea, CochleaPart.basilar, .ear, .sound),
            S("Hair cells", "Hair cells", "Bending stereocilia opens ion channels: sound → signal",
              .cochlea, CochleaPart.hairCells, .ear, .signal),
            S("Cochlear nerve", "CN VIII", "Part of CN VIII; cell bodies in the spiral ganglion",
              .auditoryPath, AuditoryPart.nerve, .ear, .signal),
            S("Cochlear nuclei", "Cochlear nuclei", "The first synapse, in the brainstem",
              .auditoryPath, AuditoryPart.nuclei, .brain, .signal),
            S("Superior olivary complex", "Olive", "First place both ears meet: it helps locate sound",
              .auditoryPath, AuditoryPart.olive, .brain, .signal),
            S("Inferior colliculus", "IC", "Midbrain relay, reached via the lateral lemniscus",
              .auditoryPath, AuditoryPart.colliculus, .brain, .signal),
            S("Medial geniculate nucleus", "MGN", "The thalamus's relay for hearing (M for music)",
              .auditoryPath, AuditoryPart.mgn, .brain, .signal),
            S("Primary auditory cortex", "A1", "Heschl's gyrus, in the temporal lobe",
              .auditoryPath, AuditoryPart.cortex, .brain, .signal),
        ],
        loops: false)

    static let motor = AnatomyJourney(
        key: "motor", title: "Motor pathway", shortTitle: "Motor", emoji: "🧠",
        tint: NSColor(srgbRed: 0.46, green: 0.92, blue: 0.56, alpha: 1),
        stops: [
            S("Primary motor cortex", "Motor cortex", "Precentral gyrus: the motor homunculus lives here",
              .motorPath, MotorPart.cortex, .brain, .signal),
            S("Corona radiata", "Corona radiata", "Fibres fan together as they descend",
              .motorPath, MotorPart.corona, .brain, .signal),
            S("Internal capsule", "Int. capsule", "The tract runs in its posterior limb",
              .motorPath, MotorPart.capsule, .brain, .signal),
            S("Cerebral peduncle", "Peduncle", "Midbrain: the tract runs in the crus cerebri",
              .motorPath, MotorPart.peduncle, .brain, .signal),
            S("Pons", "Pons", "Here the tract splits into scattered bundles",
              .motorPath, MotorPart.pons, .brain, .signal),
            S("Medullary pyramid", "Pyramid", "The tract makes a ridge on the front of the medulla",
              .motorPath, MotorPart.pyramid, .throat, .signal),
            S("Pyramidal decussation", "Decussation", "About 85–90% of the fibres cross to the other side",
              .motorPath, MotorPart.decussation, .throat, .signal),
            S("Lateral corticospinal tract", "Lat. CST", "Runs down the lateral white matter of the cord",
              .cord, CordPart.lateralTract, .cervicalCord, .signal),
            S("Anterior horn", "Anterior horn", "Upper motor neuron meets lower motor neuron",
              .cord, CordPart.anteriorHorn, .lumbarCord, .signal),
            S("Ventral root", "Ventral root", "The lower motor neuron's axon leaves the cord",
              .cord, CordPart.ventralRoot, .lumbarCord, .signal),
            S("Peripheral nerve", "Nerve", "Myelin lets the signal jump node to node",
              .nmj, NMJPart.axon, .thigh, .signal),
            S("Neuromuscular junction", "NMJ", "Acetylcholine binds nicotinic receptors",
              .nmj, NMJPart.junction, .thigh, .signal),
            S("Muscle fibre", "Muscle", "Ca²⁺ lets actin and myosin slide: contraction",
              .nmj, NMJPart.muscle, .thigh, .signal),
        ],
        loops: false)

    /// The journeys, in the order of the tiles.
    static let all: [AnatomyJourney] = [circulation, digestion, breathing, reflex, nephron, vision, hearing, motor]
}

// MARK: - Where she is: pure state and timeline (the view passes the time in)

struct AnatomyModel {

    enum Screen: Equatable { case home, journey }

    /// Where a tap landed, as far as the model cares.
    enum Target: Equatable {
        case back
        case tile(Int)
        case scene          // anywhere on a journey but the ‹
        case nothing        // the mini map on the home screen
    }

    enum Event: Equatable {
        case exit                      // ‹ on the home screen
        case picked(Int)               // a tile: it flashes, then its journey starts
        case started(Int)              // journey j begins: the traveller glides in to its first stop
        case heading(Int)              // off to stop n (n == stop count: the finish)
        case arrived(Int)              // at stop n (a light haptic)
        case completed(Int)            // journey j: at the finish
        case home(left: Int?)          // back to the tiles: `left` = the stop she left from, nil from the finish
        case ignored
    }

    static let glideTime = 0.6         // one stop to the next
    static let flashTime = 0.16        // the tile she picked flashes
    static let cheerTime = 1.0         // the traveller's little celebration at the finish
    static let finishGuard = 0.6       // a tap this soon after the finish is a leftover, not "back to the tiles"

    let journeys: [AnatomyJourney]
    private(set) var screen: Screen = .home
    private(set) var journey = 0
    /// The stop she is at or heading for: -1 before the first (entering), stops.count = the finish.
    private(set) var target = -1
    /// Where the glide began (a fractional stop), and when.
    private(set) var from: Double = -1
    private(set) var glideAt: Double = -1000
    /// The arrival at `target` has been reported.
    private(set) var arrived = true
    private(set) var flashTile: Int?
    private(set) var flashAt: Double = -1000
    private(set) var clock: Double = 0

    init(journeys: [AnatomyJourney] = AnatomyContent.all) { self.journeys = journeys }

    var current: AnatomyJourney { journeys[journey] }
    var stopCount: Int { current.stops.count }
    var atFinish: Bool { screen == .journey && target == stopCount }

    static func ease(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    /// Where the traveller is at `t`, in stops (fractional while it glides): -1 off stage left, count = the finish.
    func position(at t: Double) -> Double {
        let k = (t - glideAt) / Self.glideTime
        if k >= 1 { return Double(target) }
        return from + (Double(target) - from) * Self.ease(k)
    }

    /// 0...1 through the glide (1 when still).
    func glideProgress(at t: Double) -> Double { min(max((t - glideAt) / Self.glideTime, 0), 1) }

    /// The flash of the tile she picked, 0...1 (nil: none).
    func flash(at t: Double) -> (tile: Int, k: Double)? {
        guard let i = flashTile else { return nil }
        return (i, min(max((t - flashAt) / Self.flashTime, 0), 1))
    }

    /// Seconds since the traveller reached the finish (nil: not there).
    func cheerAge(at t: Double) -> Double? {
        guard atFinish else { return nil }
        let a = t - (glideAt + Self.glideTime)
        return a >= 0 ? a : nil
    }

    /// Is anything moving at `t`? (Frames run only then.)
    func isAnimating(at t: Double) -> Bool {
        if flashTile != nil { return true }
        guard screen == .journey else { return false }
        if !arrived || t < glideAt + Self.glideTime { return true }
        if atFinish, t < glideAt + Self.glideTime + Self.cheerTime { return true }
        return false
    }

    /// Moves the timeline on to `t`: the flash ends and the journey starts; a glide ends at its stop.
    @discardableResult
    mutating func advance(to t: Double) -> [Event] {
        clock = max(clock, t)
        var events: [Event] = []
        if let i = flashTile, t >= flashAt + Self.flashTime {
            flashTile = nil
            begin(i, at: flashAt + Self.flashTime)
            events.append(.started(i))
        }
        if screen == .journey, !arrived, t >= glideAt + Self.glideTime {
            arrived = true
            events.append(target == stopCount ? .completed(journey) : .arrived(target))
        }
        return events
    }

    /// A tap on `place` at `t`.
    mutating func tap(_ place: Target, at t: Double) -> [Event] {
        var events = advance(to: t)
        switch screen {
        case .home:
            switch place {
            case .back:
                flashTile = nil
                events.append(.exit)
            case .tile(let i) where flashTile == nil && journeys.indices.contains(i):
                flashTile = i
                flashAt = t
                events.append(.picked(i))
            default:
                events.append(.ignored)
            }
        case .journey:
            if place == .back {
                let left = atFinish ? nil : max(target, 0)
                goHome()
                events.append(.home(left: left))
            } else if atFinish {
                if arrived, t - (glideAt + Self.glideTime) >= Self.finishGuard {
                    goHome()
                    events.append(.home(left: nil))
                } else {
                    events.append(.ignored)
                }
            } else {
                from = position(at: t)
                target += 1
                glideAt = t
                arrived = false
                events.append(.heading(target))
            }
        }
        return events
    }

    /// Back on screen after a pause: a flash that was under way opens its journey now; a glide is simply over
    /// (nothing reported: a haptic for a stop reached minutes ago would make no sense).
    mutating func resume(at t: Double) {
        clock = max(clock, t)
        if let i = flashTile {
            flashTile = nil
            begin(i, at: t)
        } else if screen == .journey, !arrived || t < glideAt + Self.glideTime + Self.cheerTime {
            arrived = true
            glideAt = t - Self.glideTime - Self.cheerTime
            from = Double(target)
        }
    }

    /// The tiles again (the view calls this when it is put away).
    mutating func goHome() {
        screen = .home
        flashTile = nil
        target = -1
        from = -1
        arrived = true
    }

    private mutating func begin(_ j: Int, at t: Double) {
        journey = j
        screen = .journey
        from = -1
        target = 0
        glideAt = t
        arrived = false
    }
}
