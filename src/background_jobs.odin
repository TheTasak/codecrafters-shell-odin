package main

import "core:os"
import "core:strings"
import "core:fmt"
import "core:time"

start_background_job :: proc(args: []Arg, running_jobs: ^[dynamic]Job) -> Output {
    args_value := [dynamic]string{}
    for arg in args {
        append(&args_value, arg.value)
    }
    desc := os.Process_Desc{
        command = args_value[:],
        stdout=os.stdout,
        stderr=os.stderr
    }
    process, err := os.process_start(desc)
    if err != nil {
        return Output{stderr=os.error_string(err)}
    }

    last_job_id := len(running_jobs) > 0 ? running_jobs[len(running_jobs)-1].id : 0
    job := Job{
        id=last_job_id+1, 
        process=process, 
        command=strings.join(args_value[:], " "), 
        status = "Running"
    }
    append(running_jobs, job)

    return Output{stdout=fmt.aprintf("[%d] %d\n", len(running_jobs), process.pid)}
}

reap_jobs :: proc(running_jobs: ^[dynamic]Job, print: bool = false) -> string {
    sb := strings.builder_make()
    defer strings.builder_destroy(&sb)

    jobs_to_remove := make(map[int]bool)
    defer delete(jobs_to_remove)

    for &job, index in running_jobs {
        state, err := os.process_wait(job.process, 100*time.Millisecond)

        if state.exited {
            job.status = "Done"
            jobs_to_remove[index] = true
        }

        if !print && job.status != "Done" {
            continue
        }

        most_recent_symbol : string
        if index == len(running_jobs)-1 {
            most_recent_symbol = "+"
        } else if len(running_jobs) > 1 && index == len(running_jobs)-2 {
            most_recent_symbol = "-"
        } else {
            most_recent_symbol = " "
        }
        padded_status := strings.left_justify(job.status, 24, " ")
        command := strings.concatenate({job.command, job.status == "Done" ? "" : " &"})
        strings.write_string(&sb, fmt.aprintfln("[%d]%s  %s%s", job.id, most_recent_symbol, padded_status, command))
    }

    for i := len(running_jobs)-1; i >= 0; i -= 1 {
        if i in jobs_to_remove do ordered_remove_dynamic_array(running_jobs, i)
    }

    return strings.clone(strings.to_string(sb))
}