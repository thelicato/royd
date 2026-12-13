# Default portable graphics backend.
PRODUCT_VENDOR_PROPERTIES += \
    ro.opengles.version=196610 \
    ro.vendor.royd.graphics_backend=software

# For releases using ANGLE, select the stock ANGLE product configuration and
# package SwiftShader's CPU Vulkan driver. Older configurations can still
# select SwiftShader's standalone EGL/GLES libraries.
ifeq ($(ROYD_SOFTWARE_EGL),angle)
$(call inherit-product, $(SRC_TARGET_DIR)/product/angle_default.mk)
ifeq ($(PLATFORM_SDK_VERSION),36)
PRODUCT_PRODUCT_PROPERTIES += service.sf.prime_shader_cache=false
else
PRODUCT_SYSTEM_PROPERTIES += service.sf.prime_shader_cache=false
endif
PRODUCT_VENDOR_PROPERTIES += ro.hardware.vulkan=pastel
PRODUCT_PACKAGES += vulkan.pastel
else
PRODUCT_VENDOR_PROPERTIES += ro.hardware.egl=swiftshader
PRODUCT_PACKAGES += \
    libEGL_swiftshader \
    libGLESv1_CM_swiftshader \
    libGLESv2_swiftshader
endif

ifeq ($(ROYD_GRAPHICS_ALLOCATOR),aidl2-stablec5-memfd)
PRODUCT_PACKAGES += \
    android.hardware.graphics.allocator-service.royd \
    mapper.royd
else
PRODUCT_VENDOR_PROPERTIES += ro.hardware.gralloc=royd
PRODUCT_PACKAGES += gralloc.royd
endif

ifeq ($(ROYD_GRAPHICS_COMPOSER),aidl4-client)
PRODUCT_PACKAGES += android.hardware.graphics.composer3-service.royd
else
PRODUCT_VENDOR_PROPERTIES += ro.hardware.hwcomposer=default
PRODUCT_PACKAGES += hwcomposer.default
endif
