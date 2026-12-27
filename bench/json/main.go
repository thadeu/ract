package main

import (
	"encoding/json"
	"fmt"
	"os"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

type address struct{ City, Zip string }

type customer struct {
	ID          int
	Name, Email string
	Price       float64
	Active      bool
	Tags        []string
	Address     address
}

func read[T any](file int, price func(T) float64) float64 {
	body, err := os.ReadFile(fmt.Sprintf("%d.json", file))
	if err != nil {
		panic(err)
	}

	var list []T
	if err := json.Unmarshal(body, &list); err != nil {
		panic(err)
	}

	sum := 0.0
	for _, item := range list {
		sum += price(item)
	}

	return sum
}

func typed(file int) float64 {
	return read(file, func(c customer) float64 { return c.Price })
}

func free(file int) float64 {
	return read(file, func(c map[string]any) float64 { return c["price"].(float64) })
}

func round(work func(int) float64, parallel bool) {
	var wg sync.WaitGroup

	for file := range 8 {
		if parallel {
			wg.Go(func() { work(file) })
		} else {
			work(file)
		}
	}

	wg.Wait()
}

func peak() string {
	status, _ := os.ReadFile("/proc/self/status")
	_, rest, _ := strings.Cut(string(status), "VmHWM:")

	return strings.Fields(rest)[0]
}

func main() {
	work := typed
	if os.Args[1] == "map" {
		work = free
	}

	rounds, _ := strconv.Atoi(os.Args[3])
	times := make([]float64, rounds)

	for i := range times {
		runtime.GC()
		start := time.Now()
		round(work, os.Args[2] == "parallel")
		times[i] = float64(time.Since(start).Microseconds()) / 1000
	}

	slices.Sort(times)
	fmt.Println(times[rounds/2], peak())
}
