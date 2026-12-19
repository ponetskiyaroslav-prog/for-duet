//
//  CatMood.swift
//  FurSim
//
//  Pure logic: how the cat reacts to strokes. Stroking along the fur makes it purr,
//  against the fur makes it stop, and the purr fades slowly when you stop petting.
//

import Foundation

struct CatMood: Equatable {
    /// 0...1
    private(set) var purr: Float = 0

    mutating func update(isTouching: Bool, strokeSpeed: Float, alongGrain: Float, tool: FurTool, dt: Float) {
        let moving = isTouching && strokeSpeed > 1.5
        if moving {
            let gain: Float = tool == .hand ? 0.45 : 0.3
            if alongGrain > 0.2 {
                purr = min(1, purr + dt * gain)
            } else if alongGrain < -0.2 {
                purr = max(0, purr - dt * 0.9)
            }
        } else {
            purr = max(0, purr - dt * (isTouching ? 0.04 : 0.12))
        }
    }

    var isPurring: Bool { purr > 0.05 }
}
