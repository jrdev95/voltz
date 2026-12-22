#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // Voltz: desenha com o Skia. Medido no Flutter 3.50 com uma RX 5500 XT a
  // 144 Hz, rolando a Home: 1,1 ms por quadro, contra 5,7 ms (e picos de 18 a
  // 37 ms) do Impeller, que perdia quadros o tempo todo. Ao atualizar o
  // Flutter, meça de novo com installer/medir-rolagem.ps1.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
  // Outras formas de desenhar, para comparar.
  for (const std::string& arg : command_line_arguments) {
    if (arg == "--impeller=sim") {
      project.set_impeller_switch(flutter::ImpellerSwitch::Enabled);
    } else if (arg == "--impeller=nao") {
      project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
    } else if (arg == "--gpu=forte") {
      project.set_gpu_preference(
          flutter::GpuPreference::HighPerformancePreference);
    } else if (arg == "--ui=junta") {
      project.set_ui_thread_policy(flutter::UIThreadPolicy::RunOnPlatformThread);
    } else if (arg == "--ui=separada") {
      project.set_ui_thread_policy(flutter::UIThreadPolicy::RunOnSeparateThread);
    }
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Voltz Cine", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
