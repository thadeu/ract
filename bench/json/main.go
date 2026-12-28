package main

import (
	"encoding/json/v2"
	"fmt"
	"os"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

type address struct {
	City string `json:"city"`
	Zip  string `json:"zip"`
}

type customer struct {
	ID      int      `json:"id"`
	Name    string   `json:"name"`
	Email   string   `json:"email"`
	Price   float64  `json:"price"`
	Active  bool     `json:"active"`
	Tags    []string `json:"tags"`
	Address address  `json:"address"`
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

func serial(total func(int) float64) {
	for file := range 8 {
		total(file)
	}
}

func parallel(total func(int) float64) {
	var wg sync.WaitGroup

	for file := range 8 {
		wg.Go(func() { total(file) })
	}

	wg.Wait()
}

func channel(total func(int) float64) {
	jobs := make(chan int, 8)
	sums := make(chan float64, 8)
	var wg sync.WaitGroup

	for range 4 {
		wg.Go(func() {
			for file := range jobs {
				sums <- total(file)
			}
		})
	}

	for file := range 8 {
		jobs <- file
	}
	close(jobs)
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

	round := map[string]func(func(int) float64){"serial": serial, "parallel": parallel, "channel": channel}[os.Args[2]]
	rounds, _ := strconv.Atoi(os.Args[3])
	times := make([]float64, rounds)

	for i := range times {
		runtime.GC()
		start := time.Now()
		round(work)
		times[i] = float64(time.Since(start).Microseconds()) / 1000
	}

	slices.Sort(times)
	fmt.Println(times[rounds/2], peak())
}
