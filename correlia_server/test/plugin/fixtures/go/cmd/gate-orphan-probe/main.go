// This disposable subreaper owns the launcher and its adopted child, never
// another process of the Dart test runner.
package main

import (
	"bufio"
	"fmt"
	"net"
	"os"
	"os/exec"
	"strconv"
	"syscall"
	"time"
)

func must(err error) {
	if err != nil {
		panic(err)
	}
}
func main() {
	stage, dir := os.Args[1], os.Args[2]
	_, _, errno := syscall.Syscall6(syscall.SYS_PRCTL, 36, 1, 0, 0, 0, 0) // PR_SET_CHILD_SUBREAPER
	if errno != 0 {
		panic(errno)
	}
	var listener net.Listener
	if stage == "pre" {
		var err error
		listener, err = net.Listen("unix", dir+"/pre")
		must(err)
		defer listener.Close()
	}
	launcher := exec.Command(os.Args[3], append([]string{os.Args[4], stage, dir}, os.Args[5:]...)...)
	launcher.Stderr = os.Stderr
	pipe, err := launcher.StdoutPipe()
	must(err)
	must(launcher.Start())
	defer launcher.Process.Kill()
	guard := time.AfterFunc(2*time.Minute, func() { launcher.Process.Kill(); panic("orphan probe hung") })
	defer guard.Stop()
	line, err := bufio.NewReader(pipe).ReadString('\n')
	must(err)
	pid, err := strconv.Atoi(line[:len(line)-1])
	must(err)
	var barrier net.Conn
	if listener != nil {
		barrier, err = listener.Accept()
		must(err)
		defer barrier.Close()
		marker, err := bufio.NewReader(barrier).ReadString('\n')
		must(err)
		if marker != "pre-connect\n" {
			panic("wrong marker")
		}
	}
	must(launcher.Process.Kill())
	if launcher.Wait() == nil || launcher.ProcessState.Sys().(syscall.WaitStatus).Signal() != syscall.SIGKILL {
		panic("launcher did not die by signal")
	}
	if barrier != nil {
		_, err = barrier.Write([]byte{1})
		must(err)
	}
	var status syscall.WaitStatus
	for {
		_, err = syscall.Wait4(pid, &status, 0, nil)
		if err != syscall.EINTR {
			must(err)
			break
		}
	}
	if !status.Exited() {
		panic("adopted process did not exit normally")
	}
	fmt.Println("exit", status.ExitStatus())
}
