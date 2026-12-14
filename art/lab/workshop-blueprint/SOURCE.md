# 출처 (새 공방 시안, 비교 전용)

- 원본: 디자이너 로컬 폴더 `workshop-blueprint-alignment` (읽기 전용, 2026-12-14 복사). HTTP 미리보기 `127.0.0.1:8790/manifest.json`의 `early-workshop` 항목입니다.
- 복사한 것: `assets/workshop-slot.png` 한 장(128×116, RGBA). 바이트 그대로이며 수정하지 않았습니다.
- 복사하지 않은 것: 원본 그림(`originals/`), 주인공 정지 시안(`assets/protagonist-display.png`, **미승인 콘셉트라 쓰지 않음**), 미리보기와 참고 그림, 제작 스크립트.
- 규격 확인: manifest의 `frameBpx` 128×116, `logicalFrame` 64×58, `pivotBpx` (64,116), `groundOffsetLogical` (0,4)가 기존 `base` 슬롯과 같습니다. 실제 PNG도 128×116입니다(그림 영역 x 1–127, y 20–116).
- 검증: `SOURCE-SHA256SUMS`는 원본에서 계산했고 복사본과 일치합니다.
- 원본 해시(SHA-256):
  - `assets/workshop-slot.png` `700701e06993a1b479e25ba87f35f744f78e4c8df63c0827c507c08e8e68dc06`
  - `manifest.json` `151caae199c61540b60ba965b3fa4f06220456eb0f22685c88ff2ce3781091e7`
  - `design-review.md` `e0dfe937b0a8475fe1748ea676ad25a9d07027afb0b7bf48fe1a8d46ddef334e`
- 쓰는 곳: 실험판 `base=blueprint`(F8). 기존 공방과 같은 64×58 논리 크기, 같은 발점·문·충돌로 그림만 바꿉니다. 최종 채택이 아닙니다.
