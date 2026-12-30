fun pkgs =>
  let vulkan_tools_src = {
    version | default = pkgs.vulkan_headers_src.version,
    name = "vulkan-tools-src-%{version}",
    tag = "Source",
    object_hash | default = "1fd217d1a7adc4dd224840bd4c606bd8d8423771ce98f7d6288baba2419fccc7",
    origin = {
      tag = "Http",
      url = "https://github.com/KhronosGroup/Vulkan-Tools/archive/refs/tags/vulkan-sdk-%{version}.tar.gz",
    },
  }
  in

  # vulkaninfo (ICD/driver smoke) and vkcube (Vulkan render test) for validating
  # the venus path. cube uses the Wayland WSI (runs under Weston); X11 WSI off.
  # Shaders ship as prebuilt SPIR-V, so no glslang. Mock ICD off.
  let vulkan_tools = {
    name = "vulkan-tools-%{inputs.source.version}",
    tag = "Cmake",
    deps = {
      build = [
        pkgs.vulkan_headers,
        pkgs.vulkan_loader,
        pkgs.wayland,
        pkgs.wayland_protocols,
        pkgs.pkgconf,
      ],
      runtime = [
        pkgs.c_runtime,
        pkgs.gcc_libstdcxx,
        pkgs.wayland,
      ],
      runtime_justified = [
        { package = pkgs.vulkan_loader, reason = "Vulkan tools dlopen libvulkan.so.1" },
      ],
    },
    config = {
      cmake_args = [
        "-DBUILD_ICD=OFF",
        "-DBUILD_TESTS=OFF",
        "-DBUILD_WSI_XCB_SUPPORT=OFF",
        "-DBUILD_WSI_XLIB_SUPPORT=OFF",
        "-DBUILD_WSI_WAYLAND_SUPPORT=ON",
      ],
    },
    inputs = {
      source = pkgs.vulkan_tools_src,
    },
  }
  in

  {
    include [
      vulkan_tools_src,
      vulkan_tools,
    ],
  }
