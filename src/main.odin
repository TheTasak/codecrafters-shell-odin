package main

import "core:fmt"
import "core:strings"

main :: proc() {
    registered_completions := make(map[string]string)
    defer delete(registered_completions)

    background_jobs := make([dynamic]Job)
    defer delete(background_jobs)

    for {
        fmt.printf("%s", reap_jobs(&background_jobs))
        buf, _ := read_console(&registered_completions)
        query := strings.trim(buf, " ")
        args := parse_arguments(query)
        command := args[0].value

        redirect_pos, redirect_type, redirect_file, overwrite := parse_redirect(args)
        if redirect_pos != -1 {
            args = args[:redirect_pos]
        }

        output: Output
        
        is_background_job := parse_background_job(&args)
        if is_background_job {
            args = args[:len(args)-1]
            output = start_background_job(args, &background_jobs)
        } else {
            c_output, exit := run_command(args, &registered_completions, &background_jobs)
            if exit do break
            output = c_output
        }

        if redirect_pos != -1 && redirect_type == STDOUT_REDIRECT {
            save_to_file(redirect_file, output.stdout, overwrite)
        } else if len(output.stdout) > 0 {
            fmt.printf("%s", output.stdout)
        }

        if redirect_pos != -1 && redirect_type == STDERR_REDIRECT {
            save_to_file(redirect_file, output.stderr, overwrite)
        } else if len(output.stderr) > 0 {
            fmt.printf("%s", output.stderr)
        }
    }
}
