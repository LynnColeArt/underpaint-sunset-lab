pub const c = @cImport({
    @cInclude("X11/Xlib.h");
    @cInclude("X11/keysym.h");
    @cInclude("cairo/cairo.h");
    @cInclude("cairo/cairo-xlib.h");
    @cInclude("time.h");
    @cInclude("png.h");
    @cInclude("unistd.h");
    @cInclude("sys/file.h");
    @cInclude("sys/socket.h");
    @cInclude("sys/un.h");
    @cInclude("sys/stat.h");
    @cInclude("dirent.h");
    @cInclude("stdlib.h");
    @cInclude("stdio.h");
});
