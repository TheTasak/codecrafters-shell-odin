package main

import "core:os"
import "core:fmt"
import "core:strings"

main :: proc() {
    registered_completions := make(map[string]string)
    defer delete(registered_completions)

    background_jobs := make([dynamic]Job)
    defer delete(background_jobs)
    
    exit : bool = false

    for {
        fmt.printf("%s", reap_jobs(&background_jobs))
        
        buf, _ := read_console(&registered_completions)
        args := parse_arguments(strings.trim(buf, " "))
        
        is_background_job := parse_background_job(&args)
        redirect_pos, redirect_type, redirect_file, overwrite := parse_redirect(args)
        if redirect_pos != -1 {
            args = args[:redirect_pos]
        }
        
        commands := parse_pipeline(&args)
        prev_stdout : ^os.File
        for &command, index in commands {
            is_last_pipe := index == len(commands) - 1
            stdin_read, stdin_write, err := os.pipe()

            if err != nil {
                fmt.printf("failed to create a pipe: %s", err)
                break
            }

            exit = run_command(
                &command, 
                &registered_completions, 
                &background_jobs, 
                stdin = prev_stdout, 
                stdout = stdin_write
            )

            os.close(prev_stdout)
            os.close(stdin_write)
            prev_stdout = stdin_read

            if exit do break
        }
        if exit do break

        // I think I should read constantly the prev_stdout and print to the console 
        // while waiting for the processes to finish
        for command in commands {
            if command.process != nil do _, _ = os.process_wait(command.process^)
        }

        stdout_data, err := os.read_entire_file_from_file(prev_stdout, context.allocator)
        if err != nil {
            fmt.printfln("failed to open the last pipe")
        }

        if redirect_pos != -1 && redirect_type == STDOUT_REDIRECT {
            file, _ := open_file(redirect_file, overwrite)
            defer os.close(file)
            os.write(file, stdout_data)
        } else {
            fmt.printf("%s", string(stdout_data))
        }
        // if redirect_pos != -1 && redirect_type == STDERR_REDIRECT {
        //     file, _ := open_file(redirect_file, overwrite)
        //     defer os.close(file)
        //     os.write(file, data)
        // } else if len(output.stderr) > 0 {
        //     fmt.printf("%s", string(data))
        // }
        

        // TODO: background jobs not working
        // if is_background_job {
        //     args = args[:len(args)-1]
        //     output = start_background_job(args, &background_jobs)
        // }
    }
}
