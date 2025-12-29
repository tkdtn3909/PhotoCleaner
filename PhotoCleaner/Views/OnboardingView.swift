import SwiftUI
import Photos

struct OnboardingView: View {
    @ObservedObject var photoService: PhotoLibraryService
    
    var body: some View {
        VStack(spacing: 30) {
            Spacer()
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 80))
                .foregroundColor(.blue)
            
            VStack(spacing: 12) {
                Text("사진 접근 권한이 필요해요")
                    .font(.title2.bold())
                Text("비슷한 사진을 묶어서 보여드리기 위해\n사진첩 접근 권한이 꼭 필요합니다.")
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
            }
            
            Button(action: { photoService.requestPermission() }) {
                Text("권한 허용하기")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
            }
            .padding(.horizontal, 40)
            
            Spacer()
        }
        .padding()
    }
}
