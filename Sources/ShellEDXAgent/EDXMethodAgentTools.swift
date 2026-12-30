//
//  EDXMethodAgentTools.swift
//  Role: The Quantification and Fitting settings of `set_eds` and `get_eds` (EMSuiteUI#313): the background, the beam energy, the
//        absorption correction, the thickness, the density, the estimator, the axis lock and the upper end of the fit. They are written through
//        `EDXSession.changeMethod`, the call the inspector's controls make, so the fit follows them once Quantify has run.
//        Not here: typed k-factors and the zeta and cross-section factors (sheets of their own), sigma_k and the polynomial order.
//

import ShellAgentDoor
import ShellEDXModel
import ShellSpectroscopy
import SpectroEDX

extension EDXAgentTools {
    /// The backgrounds in the tools' words, the default first.
    static let backgrounds: [(name: String, background: QuantificationMethod.Background)] = [
        ("smooth", .flexible), ("polynomial", .wholeRangePolynomial6), ("al_k_edge", .empiricalWithAlEdge),
    ]

    static var methodParameters: [AgentParameter] {
        [
            AgentParameter("continuum", .choice(backgrounds.map(\.name)),
                           summary: "The background: smooth (a smooth curve on Kramers' law, the default), polynomial (exSpy's; a little Mg beside much Al reads far too high) or al_k_edge (a fitted continuum with a step at the Al K edge, only for specimens with Al; such Mg reads too low). Each brings its estimator: poisson with smooth, least_squares with the others."),
            AgentParameter("beam_energy_kev", .number(0...1000), summary: "The beam energy; 0 goes back to the file's."),
            AgentParameter("absorption", .boolean, summary: "The absorption correction; it also needs the thickness."),
            AgentParameter("thickness_nm", .number(0...1_000_000), summary: "The specimen's thickness; 0 clears it."),
            AgentParameter("thickness_sigma_nm", .number(0...1_000_000), summary: "The thickness's uncertainty."),
            AgentParameter("density_g_per_cm3", .number(0...EDXRoomFormat.densityMaximum),
                           summary: "The specimen's density, for the absorption correction (MgO 3.58); 0 clears it: the weight mean of the elements, wrong for oxides and nitrides."),
            AgentParameter("estimator", .choice(["least_squares", "poisson"]), summary: "How the spectrum is fitted; without it a change of the continuum brings the one that belongs to it."),
            AgentParameter("lock_axis", .boolean, summary: "true: keep the file's energy axis, no refinement of offset, gain and width."),
            AgentParameter("fit_to_kev", .number(0...1000), summary: "Upper end of the fitted range, above 0.2; 0 is the default range."),
        ]
    }

    /// The settings one call gives, checked before anything changes; a setting not given stays nil and is left alone.
    struct MethodChange {
        var background: QuantificationMethod.Background?
        /// The typed beam energy; `.some(nil)` goes back to the file's.
        var beam: Double??
        var absorption: Bool?
        var thickness: Double?
        var thicknessSigma: Double?
        /// The typed density; `.some(nil)` goes back to the elements' mean.
        var density: Double??
        var estimator: QuantificationMethod.Estimator?
        var lockAxis: Bool?
        /// The upper end of the fit; `.some(nil)` is the default range.
        var fitTo: Double??

        @MainActor static func read(_ a: [String: String], in s: EDXSession) -> Result<MethodChange, Refusal> {
            var change = MethodChange()
            change.background = a["continuum"].flatMap { name in EDXAgentTools.backgrounds.first { $0.name == name }?.background }
            change.estimator = a["estimator"].map { $0 == "poisson" ? .poissonMaximumLikelihood : .leastSquares }
            change.absorption = a["absorption"].map { $0 == "true" }
            change.lockAxis = a["lock_axis"].map { $0 == "true" }
            if change.absorption == true, let why = s.absorptionUnavailableReason {
                return .failure(Refusal(status: 409, message: why))
            }
            if let beam = a["beam_energy_kev"].flatMap(Double.init) {
                change.beam = .some(beam == 0 || beam == s.fileBeamEnergy ? nil : beam)
            }
            change.thickness = a["thickness_nm"].flatMap(Double.init)
            change.thicknessSigma = a["thickness_sigma_nm"].flatMap(Double.init)
            if change.thicknessSigma != nil, (change.thickness ?? s.method.thickness?.nanometres ?? 0) <= 0 {
                return .failure(Refusal(status: 409, message: "thickness_sigma_nm needs a thickness: give thickness_nm too."))
            }
            if let density = a["density_g_per_cm3"].flatMap(Double.init) { change.density = .some(density > 0 ? density : nil) }
            if let end = a["fit_to_kev"].flatMap(Double.init) {
                guard end == 0 || end > EDXRoomFormat.fitToMinimumKeV else {
                    return .failure(Refusal(status: 400, message: "fit_to_kev must be above \(EDXRoomFormat.fitToMinimumKeV), or 0 for the default range."))
                }
                change.fitTo = .some(end == 0 ? nil : end)
            }
            return .success(change)
        }

        /// All but the background, which `EDXSession.changeMethod(background:)` takes with its estimator before these.
        func apply(_ m: inout QuantificationMethod) {
            if let beam { m.beamEnergyKeV = beam }
            if let absorption { m.absorptionCorrection = absorption }
            if let thickness {
                m.thickness = thickness > 0 ? .init(nanometres: thickness, sigmaNanometres: m.thickness?.sigmaNanometres ?? 0) : nil
            }
            if let thicknessSigma, let t = m.thickness { m.thickness = .init(nanometres: t.nanometres, sigmaNanometres: thicknessSigma) }
            if let density { m.densityGPerCm3 = density }
            if let estimator { m.estimator = estimator }
            if let lockAxis { m.lockEnergyAxis = lockAxis ? true : nil }
            if let fitTo { m.fitToKeV = fitTo }
        }
    }

    /// The settings as the inspector shows them, in `set_eds`'s words.
    @MainActor static func methodSummary(_ s: EDXSession) -> [String: Any] {
        let m = s.method
        var out: [String: Any] = [
            "continuum": backgrounds.first { $0.background == m.background }?.name ?? m.background.rawValue,
            "absorption": s.absorptionUnavailableReason == nil && m.absorptionCorrection,
            "estimator": m.estimator == .poissonMaximumLikelihood ? "poisson" : "least_squares",
            "lock_axis": m.lockEnergyAxis == true,
            "sigma_k_percent": m.sigmaK * 100,
            "k_factors": m.kFactorSource == .typed ? "typed" : "computed",
        ]
        if m.background == .wholeRangePolynomial6 { out["polynomial_order"] = m.polynomialOrder ?? 6 }
        if let t = m.thickness {
            out["thickness_nm"] = t.nanometres
            out["thickness_sigma_nm"] = t.sigmaNanometres
        }
        if let density = m.densityGPerCm3 { out["density_g_per_cm3"] = density }
        if let end = m.fitToKeV { out["fit_to_kev"] = end }
        return out
    }
}
