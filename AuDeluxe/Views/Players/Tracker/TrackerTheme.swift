//
//  TrackerTheme.swift
//  AuDeluxe
//

import SwiftUI

enum TrackerTheme: String, CaseIterable, Identifiable {
    case proTracker
    case modernDark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .proTracker: "ProTracker"
        case .modernDark: "Dark"
        }
    }

    var next: TrackerTheme {
        switch self {
        case .proTracker: .modernDark
        case .modernDark: .proTracker
        }
    }

    var chromeBackground: Color {
        switch self {
        case .proTracker: Color(red: 0.56, green: 0.56, blue: 0.58)
        case .modernDark: Color(red: 0.14, green: 0.15, blue: 0.17)
        }
    }

    var chromeText: Color {
        switch self {
        case .proTracker: Color(red: 0.08, green: 0.08, blue: 0.10)
        case .modernDark: Color(red: 0.88, green: 0.90, blue: 0.94)
        }
    }

    var chromeSecondaryText: Color {
        switch self {
        case .proTracker: Color(red: 0.22, green: 0.22, blue: 0.26)
        case .modernDark: Color(red: 0.58, green: 0.62, blue: 0.69)
        }
    }

    var bevelLight: Color {
        switch self {
        case .proTracker: Color(red: 0.83, green: 0.83, blue: 0.85)
        case .modernDark: Color.white.opacity(0.10)
        }
    }

    var bevelDark: Color {
        switch self {
        case .proTracker: Color(red: 0.22, green: 0.22, blue: 0.24)
        case .modernDark: Color.black.opacity(0.65)
        }
    }

    var buttonFill: Color {
        switch self {
        case .proTracker: Color(red: 0.62, green: 0.62, blue: 0.65)
        case .modernDark: Color(red: 0.20, green: 0.21, blue: 0.25)
        }
    }

    var buttonActiveFill: Color {
        switch self {
        case .proTracker: Color(red: 0.42, green: 0.44, blue: 0.50)
        case .modernDark: Color.accentColor.opacity(0.28)
        }
    }

    var lcdBackground: Color {
        switch self {
        case .proTracker: Color(red: 0.02, green: 0.04, blue: 0.10)
        case .modernDark: Color(red: 0.07, green: 0.08, blue: 0.10)
        }
    }

    var lcdLabel: Color {
        switch self {
        case .proTracker: Color(red: 0.48, green: 0.66, blue: 0.90)
        case .modernDark: Color(red: 0.52, green: 0.58, blue: 0.68)
        }
    }

    var lcdValue: Color {
        switch self {
        case .proTracker: Color(red: 0.98, green: 0.82, blue: 0.24)
        case .modernDark: Color(red: 0.92, green: 0.95, blue: 1.0)
        }
    }

    var gridBackground: Color {
        switch self {
        case .proTracker: Color(red: 0.015, green: 0.038, blue: 0.10)
        case .modernDark: Color(red: 0.06, green: 0.065, blue: 0.085)
        }
    }

    var gridRail: Color {
        switch self {
        case .proTracker: Color(red: 0.26, green: 0.36, blue: 0.58).opacity(0.65)
        case .modernDark: Color.white.opacity(0.09)
        }
    }

    var beatRowBackground: Color {
        switch self {
        case .proTracker: Color(red: 0.08, green: 0.15, blue: 0.30).opacity(0.62)
        case .modernDark: Color.white.opacity(0.035)
        }
    }

    var barRowBackground: Color {
        switch self {
        case .proTracker: Color(red: 0.12, green: 0.22, blue: 0.42).opacity(0.72)
        case .modernDark: Color.white.opacity(0.07)
        }
    }

    var activeRowBackground: Color {
        switch self {
        case .proTracker: Color(red: 0.20, green: 0.34, blue: 0.62)
        case .modernDark: Color.purple.opacity(0.38)
        }
    }

    var activeRowBorderTop: Color {
        switch self {
        case .proTracker: Color(red: 0.72, green: 0.84, blue: 1.0)
        case .modernDark: Color.purple.opacity(0.85)
        }
    }

    var activeRowBorderBottom: Color {
        switch self {
        case .proTracker: Color(red: 0.06, green: 0.12, blue: 0.24)
        case .modernDark: Color.black.opacity(0.65)
        }
    }

    var rowNumberColor: Color {
        switch self {
        case .proTracker: Color(red: 0.70, green: 0.78, blue: 0.94)
        case .modernDark: Color(red: 0.60, green: 0.64, blue: 0.72)
        }
    }

    var rowBeatNumberColor: Color {
        switch self {
        case .proTracker: Color(red: 1.0, green: 0.82, blue: 0.22)
        case .modernDark: Color(red: 0.98, green: 0.80, blue: 0.30)
        }
    }

    var noteColor: Color {
        switch self {
        case .proTracker: Color(red: 0.82, green: 0.93, blue: 1.0)
        case .modernDark: Color.white
        }
    }

    var instrumentColor: Color {
        switch self {
        case .proTracker: Color(red: 1.0, green: 0.74, blue: 0.22)
        case .modernDark: Color(red: 0.38, green: 0.88, blue: 0.98)
        }
    }

    var volumeColor: Color {
        switch self {
        case .proTracker: Color(red: 0.38, green: 0.94, blue: 0.56)
        case .modernDark: Color(red: 0.45, green: 0.90, blue: 0.55)
        }
    }

    var effectColor: Color {
        switch self {
        case .proTracker: Color(red: 1.0, green: 0.46, blue: 0.74)
        case .modernDark: Color(red: 1.0, green: 0.52, blue: 0.76)
        }
    }

    var scopeLeftColor: Color {
        switch self {
        case .proTracker: Color(red: 0.36, green: 0.92, blue: 1.0)
        case .modernDark: Color(red: 0.36, green: 0.88, blue: 1.0)
        }
    }

    var scopeRightColor: Color {
        switch self {
        case .proTracker: Color(red: 1.0, green: 0.78, blue: 0.24)
        case .modernDark: Color(red: 0.98, green: 0.60, blue: 0.34)
        }
    }
}

struct BeveledPanelModifier: ViewModifier {
    let theme: TrackerTheme
    let inset: Bool

    func body(content: Content) -> some View {
        let topLeft = inset ? theme.bevelDark : theme.bevelLight
        let bottomRight = inset ? theme.bevelLight : theme.bevelDark

        content
            .overlay(alignment: .top) { Rectangle().fill(topLeft).frame(height: 1) }
            .overlay(alignment: .leading) { Rectangle().fill(topLeft).frame(width: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(bottomRight).frame(height: 1) }
            .overlay(alignment: .trailing) { Rectangle().fill(bottomRight).frame(width: 1) }
    }
}

extension View {
    func trackerBevel(_ theme: TrackerTheme, inset: Bool = false) -> some View {
        modifier(BeveledPanelModifier(theme: theme, inset: inset))
    }
}
