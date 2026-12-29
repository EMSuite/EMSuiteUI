//
//  EDXBackground.swift
//  EMSuiteUI: the EDS room's choice of the background under the lines.
//
//  Role: a background and the fit it was checked with are one choice (EMSuiteUI#395). The two older backgrounds are fitted by least squares, as
//  exSpy does; the smooth curve by Poisson maximum likelihood. Mixed, they are neither the reference nor the checked default: the smooth curve
//  with least squares reads a little Mg beside much Al 3 to 17 % too low (SpectroKit#176). The estimator stays a setting of its own.
//

import SpectroEDX

nonisolated extension QuantificationMethod.Background {
    /// The estimator this background was checked with.
    public var estimator: QuantificationMethod.Estimator {
        switch self {
        case .flexible: .poissonMaximumLikelihood
        case .wholeRangePolynomial6, .empiricalWithAlEdge: .leastSquares
        }
    }
}

nonisolated extension QuantificationMethod {
    /// Takes a background with the estimator that belongs to it.
    public mutating func choose(_ background: Background) {
        self.background = background
        estimator = background.estimator
    }
}
