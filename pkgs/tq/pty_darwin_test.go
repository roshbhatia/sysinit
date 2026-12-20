package main

import (
	"bytes"
	"os"
	"syscall"
	"unsafe"
)

func openPTY() (*os.File, string, error) {
	master, err := os.OpenFile("/dev/ptmx", os.O_RDWR|syscall.O_NOCTTY, 0)
	if err != nil {
		return nil, "", err
	}
	name := make([]byte, 128)
	for _, call := range []struct {
		request  uintptr
		argument uintptr
	}{
		{syscall.TIOCPTYGRANT, 0},
		{syscall.TIOCPTYUNLK, 0},
		{syscall.TIOCPTYGNAME, uintptr(unsafe.Pointer(&name[0]))},
	} {
		if _, _, errno := syscall.Syscall(syscall.SYS_IOCTL, master.Fd(), call.request, call.argument); errno != 0 {
			_ = master.Close()
			return nil, "", errno
		}
	}
	return master, string(name[:bytes.IndexByte(name, 0)]), nil
}
