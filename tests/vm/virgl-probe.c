// Standalone guest probe. Build with -lEGL -lGLESv2 -lgbm.
// With --hold, keep the context until a newline arrives after guest wake.
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <fcntl.h>
#include <gbm.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int readback(int reverse) {
    for (int i = 0; i < 2; ++i) {
        const int red = i ^ reverse;
        unsigned char pixel[4] = {0};
        glClearColor(red, 1 - red, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        glReadPixels(3, 3, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
        if (glGetError() != GL_NO_ERROR || pixel[0] != 255 * red ||
            pixel[1] != 255 * (1 - red) || pixel[2] || pixel[3] != 255) {
            fprintf(stderr, "Incorrect pixel %u %u %u %u\n",
                    pixel[0], pixel[1], pixel[2], pixel[3]);
            return 1;
        }
    }
    puts(reverse ? "PASS retained context" : "PASS new context");
    return 0;
}

static int probe(const char *mode, int hold) {
    int fd = -1;
    struct gbm_device *device = NULL;
    EGLDisplay display;
    if (!strcmp(mode, "virgl")) {
        if (unsetenv("LIBGL_ALWAYS_SOFTWARE")) return 1;
        const char *node = getenv("PRIME_VM_RENDER_NODE");
        fd = open(node ? node : "/dev/dri/renderD128", O_RDWR | O_CLOEXEC);
        if (fd < 0 || !(device = gbm_create_device(fd))) {
            fputs("Cannot open guest render node\n", stderr);
            return 1;
        }
        display = eglGetPlatformDisplay(EGL_PLATFORM_GBM_KHR, device, NULL);
    } else {
        if (setenv("LIBGL_ALWAYS_SOFTWARE", "1", 1)) return 1;
        display = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    }
    if (!display || !eglInitialize(display, NULL, NULL)) {
        fputs("EGL initialization failed\n", stderr);
        return 1;
    }
    const EGLint attrs[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
    EGLContext context = eglCreateContext(display, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, attrs);
    if (!context || !eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context)) {
        fputs("EGL context creation failed\n", stderr);
        return 1;
    }
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    printf("Renderer %s\n", renderer ? renderer : "unknown");
    if (!renderer || !strstr(renderer, device ? "virgl" : "llvmpipe")) {
        fputs("Unexpected renderer\n", stderr);
        return 1;
    }
    GLuint fb, rb;
    glGenFramebuffers(1, &fb);
    glBindFramebuffer(GL_FRAMEBUFFER, fb);
    glGenRenderbuffers(1, &rb);
    glBindRenderbuffer(GL_RENDERBUFFER, rb);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA4, 16, 16);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, rb);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        fputs("Incomplete framebuffer\n", stderr);
        return 1;
    }
    int failed = readback(0);
    if (!failed && hold) {
        puts("Waiting for wake signal");
        if (getchar() != '\n') failed = 1;
        else if (readback(1)) failed = 3;
    }
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(display, context);
    eglTerminate(display);
    if (device) gbm_device_destroy(device);
    if (fd >= 0) close(fd);
    return failed;
}

int main(int argc, char **argv) {
    int hold = argc == 3 && !strcmp(argv[2], "--hold");
    if ((argc != 2 && !hold) || (strcmp(argv[1], "virgl") && strcmp(argv[1], "software"))) {
        fputs("Usage: virgl-probe virgl|software [--hold]\n", stderr);
        return 2;
    }
    setbuf(stdout, NULL);
    int result = probe(argv[1], hold);
    if (result != 3) return result;
    fputs("FAIL retained context, reinitializing EGL\n", stderr);
    eglReleaseThread();
    if (!strcmp(argv[1], "virgl")) {
        if (probe("software", 0)) return 1;
        puts("PASS temporary software fallback");
        eglReleaseThread();
    }
    if (probe(argv[1], 0)) return 1;
    puts("PASS reinitialized context");
    return 3; // Keep the retained-context failure visible to automation.
}
