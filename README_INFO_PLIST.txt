이 앱이 작동하려면 Xcode의 Info.plist (혹은 프로젝트 설정의 Info 탭)에 다음 키를 반드시 추가해야 합니다:

Key: Privacy - Photo Library Usage Description
Value: 비슷한 사진들을 묶어 정리하기 위해 사진첩 접근 권한이 필요합니다.

또한, 사진 삭제 기능을 위해 다음 키도 권장됩니다:
Key: Privacy - Photo Library Additions Usage Description
Value: 사진을 정리하고 관리하기 위해 권한이 필요합니다.
