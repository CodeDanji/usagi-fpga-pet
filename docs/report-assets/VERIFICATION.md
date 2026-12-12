# 최종 카메라판 검증 자료

2026년 12월 10일 Vivado 2024.2 및 XSim 기록. 대상 FPGA는 Spartan-7 xc7s75fgga484-1이다.

## FPGA 배선과 설계 규칙 검사

| 빌드 | WNS | WHS | 타이밍 위반 경로 | DRC 오류 |
| --- | ---: | ---: | ---: | ---: |
| 12월 10일 배포판 | +6.190 ns | +0.051 ns | 0 | 0 |
| G 버튼 전환을 추가한 빌드 | +6.190 ns | +0.050 ns | 0 | 0 |

두 타이밍 보고서의 결론은 `All user specified timing constraints are met.`이다. DRC 보고서에는 배포판 58개, G 전환 빌드 46개의 경고 항목이 기록됐다. G 전환 빌드의 실행 로그는 `DRC finished with 0 Errors`와 `write_bitstream completed successfully`를 기록했다.

## 같은 사진의 필터 연산 비교

XSim의 `tb_final_camera` 실행 로그에 다음 결과가 기록됐다.

```text
PASS final camera: poses, AR buttons, identical serial/parallel photo pixels, and 9,600/19,200 filter clocks
```

병렬 방식은 120×160 촬영본의 19,200픽셀을 9,600클록에 처리했고, 순차 방식은 19,200클록에 처리했다. 두 방식에서 RGB 출력이 일치했다. 이 값은 필터 회로의 연산 클록 수다.

## 비트스트림

- [12월 10일 배포판](../../board/final_camera/usagi_final_camera.bit)
- [G 버튼 전환 비교판](../../board/final_camera/usagi_final_camera_filter_toggle.bit) · SHA-256 `ca78ee472e1ce3c60cd6d0cbfeb948870c5443569ae311a03057b88c3455a470`

G 전환 비교판은 로컬 소스에서 생성한 산출물이며 실물 보드 동작은 추가로 확인해야 한다.

## 원본 기록 위치

- 배포판 타이밍과 DRC: `build/final_camera/timing.rpt`, `build/final_camera/drc.rpt`
- G 전환 XSim: `build/final_camera/sim_filter_toggle/filter_toggle_xsim.log`
- G 전환 배선과 비트스트림: `final.runs/impl_1/usagi_board_top_timing_summary_routed.rpt`, `usagi_board_top_drc_routed.rpt`, `runme.log`
