import SwiftUI

struct Beam: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.width * 0.37, y: 0))
            p.addLine(to: CGPoint(x: rect.width * 0.63, y: 0))
            p.addLine(to: CGPoint(x: rect.width, y: rect.height))
            p.addLine(to: CGPoint(x: 0, y: rect.height))
            p.closeSubpath()
        }
    }
}

struct UFOScene: View {
    let state: LightState
    let stale: Bool
    private var lightColor: Color { state.color.displayColor }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("YOUR UFO").tracking(2)
                Spacer()
                Text(stale ? "LAST KNOWN STATE" : state.ledOn ? "LIGHT ON" : "LIGHT OFF")
                    .foregroundStyle(state.ledOn ? OrbitTheme.lime : OrbitTheme.muted)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(OrbitTheme.line))
            }
            .font(.caption2.monospaced()).foregroundStyle(OrbitTheme.muted)
            .padding(22)

            ZStack {
                Circle().stroke(OrbitTheme.lime.opacity(0.08), lineWidth: 1).frame(width: 260, height: 260)
                Circle().stroke(OrbitTheme.lime.opacity(0.06), style: StrokeStyle(lineWidth: 1, dash: [3, 7])).frame(width: 350, height: 350)
                Image(systemName: "sparkle").font(.system(size: 7)).foregroundStyle(OrbitTheme.lime.opacity(0.6)).offset(x: -112, y: -75)
                Circle().fill(OrbitTheme.lime.opacity(0.5)).frame(width: 3, height: 3).offset(x: 122, y: -28)
                Beam().fill(LinearGradient(colors: [lightColor.opacity(0.4), lightColor.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 260, height: 155).offset(y: 70)
                    .opacity(state.ledOn ? state.brightness.intensity : 0)
                Ellipse().fill(RadialGradient(colors: [state.ledOn ? lightColor.opacity(0.25) : .black.opacity(0.3), .clear], center: .center, startRadius: 1, endRadius: 110))
                    .frame(width: 250, height: 45).offset(y: 128)
                saucer.rotationEffect(.degrees(-10)).offset(y: -35)
            }
            .frame(height: 300)
            .frame(maxWidth: .infinity)
            .clipped()
            .accessibilityHidden(true)

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("ufo-light / 01").font(.caption2.monospaced()).tracking(2).foregroundStyle(OrbitTheme.muted)
                    Text(state.ledOn ? "당신을 위한 작은 빛" : "조용히, 기다리는 중")
                        .font(.title3.weight(.medium))
                }
                Spacer()
                Image(systemName: "sparkle").font(.system(size: 30, weight: .ultraLight)).foregroundStyle(OrbitTheme.lime)
            }.padding(22)
            Rectangle().fill(OrbitTheme.line).frame(height: 1)
            HStack(spacing: 8) {
                Circle().fill(state.isNear ? OrbitTheme.lime : OrbitTheme.muted).frame(width: 6, height: 6)
                Text(state.mode == .manual ? "수동 제어 중 · 센서 무시" : state.isNear ? "40cm 이내 접근 감지" : "접근 대기 중")
                    .font(.caption).foregroundStyle(OrbitTheme.muted)
                Spacer(minLength: 4)
                Text(state.distanceCm.map { "\(Int($0.rounded()))" } ?? "—").font(.title3.monospacedDigit())
                Text("cm").font(.caption).foregroundStyle(OrbitTheme.muted)
            }.padding(.horizontal, 22).padding(.vertical, 18)
        }
        .background(RadialGradient(colors: [Color(red: 0.16, green: 0.19, blue: 0.12), OrbitTheme.panel], center: .center, startRadius: 0, endRadius: 300))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(OrbitTheme.line))
        .animation(.easeInOut(duration: 0.5), value: state.ledOn)
        .animation(.easeInOut(duration: 0.3), value: state.brightness)
        .animation(.easeInOut(duration: 0.3), value: state.color)
    }

    private var saucer: some View {
        ZStack {
            UnevenRoundedRectangle(topLeadingRadius: 70, bottomLeadingRadius: 15, bottomTrailingRadius: 15, topTrailingRadius: 70)
                .fill(RadialGradient(colors: [Color(red: 0.68, green: 0.74, blue: 0.6), Color(red: 0.22, green: 0.3, blue: 0.2), Color(red: 0.07, green: 0.12, blue: 0.08)], center: .topLeading, startRadius: 0, endRadius: 130))
                .overlay(UnevenRoundedRectangle(topLeadingRadius: 70, bottomLeadingRadius: 15, bottomTrailingRadius: 15, topTrailingRadius: 70).stroke(.white.opacity(0.25)))
                .frame(width: 115, height: 83).offset(y: -29)
            Ellipse().fill(LinearGradient(colors: [Color(red: 0.72, green: 0.77, blue: 0.64), Color(red: 0.35, green: 0.42, blue: 0.28), Color(red: 0.08, green: 0.14, blue: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 248, height: 72)
                .overlay(Ellipse().stroke(.white.opacity(0.22), lineWidth: 1))
                .shadow(color: .black.opacity(0.3), radius: 15, y: 15)
            Ellipse().trim(from: 0, to: 0.5).stroke(Color(red: 0.45, green: 0.54, blue: 0.31), lineWidth: 2)
                .frame(width: 239, height: 30).offset(y: 15)
            Ellipse().fill(state.ledOn ? lightColor : Color(red: 0.32, green: 0.38, blue: 0.23))
                .frame(width: 106, height: 12).offset(y: 32)
                .shadow(color: state.ledOn ? lightColor.opacity(state.brightness.intensity) : .clear, radius: 18)
        }.frame(width: 250, height: 125)
    }
}
