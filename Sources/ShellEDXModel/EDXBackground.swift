//
//  EDXBackground.swift
//  EMSuiteUI: the EDS room's choice of the background under the lines.
//
//  Role: a background and the fit it was checked with are one choice (EMSuiteUI#395). The polynomial is fitted by least squares, as exSpy does,
//  and so is the continuum with the Al K edge; the smooth curve by Poisson maximum likelihood. With least squares the smooth curve reads a
//  little Mg beside much Al too low (SpectroKit#176, docs/parity.md there). The estimator stays a setting of its own.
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

    /// What is fitted under the lines and how: it moves from one method to another as one, so that no pair comes about that nobody chose.
    struct BackgroundChoice: Equatable, Sendable {
        var background: Background
        var estimator: Estimator
        var polynomialOrder: Int?
    }

    var backgroundChoice: BackgroundChoice {
        get { .init(background: background, estimator: estimator, polynomialOrder: polynomialOrder) }
        set { (background, estimator, polynomialOrder) = (newValue.background, newValue.estimator, newValue.polynomialOrder) }
    }
}
