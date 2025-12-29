import SwiftUI

struct HomeHeader: View {
    @ObservedObject var photoService: PhotoLibraryService
    @Binding var isEditMode: Bool
    @Binding var selection: Set<String>
    @Binding var showingArchiveSheet: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text("비슷한 사진")
                    .font(.system(size: 28, weight: .bold))
                
                Spacer()
                
                HStack(spacing: 12) {
                    if !photoService.photoGroups.isEmpty {
                        Button {
                            withAnimation {
                                isEditMode.toggle()
                                if !isEditMode { selection.removeAll() }
                            }
                        } label: {
                            Text(isEditMode ? "취소" : "선택")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(isEditMode ? .secondary : .blue)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color(uiColor: .systemGray6))
                                .clipShape(Capsule())
                        }
                    }
                    
                    circularButton(icon: "archivebox", color: .blue) {
                        showingArchiveSheet = true
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 10)
            .padding(.bottom, 0)
        }
        .background {
            ZStack {
                Color.clear
                    .background(.regularMaterial)
                    .ignoresSafeArea(edges: .top)
            }
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: 0.8),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea(edges: .top)
        }
    }
    
    private func circularButton(icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 36, height: 36)
                .background(Color(uiColor: .systemGray6))
                .clipShape(Circle())
        }
    }
}
