package main

import "core:time"
import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"

Command :: enum {
    EXIT,
    ECHO,
    TYPE,
    PWD,
    CD,
    WRITE,
    COMPLETE,
    JOBS
}

Commands :: [Command]string {
    .EXIT = "exit",
    .ECHO = "echo",
    .TYPE = "type",
    .PWD = "pwd",
    .CD = "cd",
    .WRITE = "write",
    .COMPLETE = "complete",
    .JOBS = "jobs"
}

Output :: struct {
    stdout: string,
    stderr: string,
}

Job :: struct {
    id: int,
    process: os.Process,
    command: string,
    status: string
}


is_executable :: proc(filepath: string) -> bool {
    if os.exists(filepath){
        perms, err := os.stat(filepath, context.allocator)
        defer os.file_info_delete(perms, context.allocator)
        if .Execute_User in perms.mode && err == nil {
            return true
        }
    }
    return false
}

list_env_paths :: proc() -> []string {
    path_var := os.get_env_alloc("PATH", context.temp_allocator)
    paths := strings.split(string(path_var), ":")
    return paths
}

get_env_path :: proc(command: string) -> string {
    paths := list_env_paths()
    
    for path in paths {
        filepath := strings.concatenate({path, "/", command})
        if is_executable(filepath) {
            return filepath
        }
    }
    return ""
}

check_external :: proc(command: string) -> (string, bool) {
    if path := get_env_path(command); path != "" {
        return path, true
    }
    return "", false
}

execute_program :: proc(command: ^CommandArgs, stdin: ^os.File, stdout: ^os.File) {
    args_value := [dynamic]string{}
    defer delete(args_value)
    for arg in command.args {
        append(&args_value, arg.value)
    }

    desc := os.Process_Desc{
        command = args_value[:],
        stdin = stdin,
        stdout = stdout,
        stderr = os.stderr
    }
    p, p_err := os.process_start(desc)
    
    if p_err != nil {
        fmt.printf("failed to start a process: %s", p_err)
        return
    }

    command.process = &p
    return
}

echo :: proc(args: []Arg) -> Output {
    output_arr : [dynamic]string

    for arg in args {
        append(&output_arr, arg.value)
    }

    return Output{stdout=fmt.aprintfln("%s", strings.join(output_arr[:], " "))}
}

type :: proc(args: []Arg) -> Output {
    if len(args) == 0 {
        return Output{stderr="type: no command specified"}
    }
    command := args[0].value

    // locate built-in commands 
    for c in Commands {
        if strings.starts_with(command, c) {
            return Output{stdout=fmt.aprintf("%s is a shell builtin", c)}
        }
    }

    // locate executables using PATH
    path := get_env_path(command)
    if path != "" {
        return Output{stdout=fmt.aprintf("%s is %s", command, path)}
    } else {
        return Output{stderr=fmt.aprintf("%s: not found", command)}
    }
}

pwd :: proc() -> Output {
    path, err := os.get_working_directory(context.temp_allocator)
    if err != nil {
        return Output{stderr=fmt.aprintf("%s", err)}
    } else {
        return Output{stdout=fmt.aprintf("%s", path)}
    }
}

cd :: proc(args: []Arg) -> Output {
    if len(args) == 0 {
        return Output{stderr="cd: no directory specified"}
    }

    path := args[0].value
    if strings.starts_with(path, "~") {
        buf := [256]u8{}
        path_var := os.get_env_buf(buf[:], "HOME")
        path, _ = strings.replace(path, "~", path_var, 1)
    }
    if err := os.change_directory(path); err != nil {
        return Output{stderr=fmt.aprintf("cd: %s: No such file or directory", path)}
    }
    return Output{}
}

open_file :: proc(filename: string, overwrite: bool = true) -> (file: ^os.File, error: os.Error) {
    f : ^os.File
    flags : os.File_Flags

    if overwrite {
        flags = os.File_Flags{.Write, .Trunc}
    } else {
        flags = os.File_Flags{.Write, .Append}
    }

    if os.exists(filename) {
        f, error = os.open(filename, flags=flags)
    } else {
        f, error = os.create(filename)
    }

    if error != nil {
        return nil, error
    } else {
        return f, nil
    }
}

complete :: proc(args: []Arg, registered_completions: ^map[string]string) -> Output {
    flags := make_map(map[string]Flag)
    flags["-C"] = Flag{name = "C", num_args = 2, arguments = {}}
    flags["-p"] = Flag{name = "p", num_args = 1, arguments = {}}
    flags["-r"] = Flag{name = "r", num_args = 1, arguments = {}}

    err := parse_flags(args, &flags)
    if err != nil {
        // would be cool to print the text that is related to the error from parsing
        return Output{stderr="complete: arguments error"}
    }

    for key, flag in flags {
        if key == "-p" {
            compl_type := flag.arguments[0].value
            if compl_type in registered_completions {
                compl := registered_completions[compl_type]
                return Output{stdout=fmt.aprintf("complete -C '%s' %s", compl, compl_type)}
            } else {
                return Output{stderr=fmt.aprintf("complete: %s: no completion specification", compl_type)}
            }
        } else if key == "-C" {
            registered_completions[flag.arguments[1].value] = flag.arguments[0].value
            return Output{}
        } else if key == "-r" {
            delete_key(registered_completions, flag.arguments[0].value)
        }
    }
    return Output{stdout=""}
}

jobs :: proc(background_jobs: ^[dynamic]Job) -> Output {
    return Output{stdout=reap_jobs(background_jobs, print=true)}
}

run_command :: proc(command: ^CommandArgs, registered_completions: ^map[string]string, background_jobs: ^[dynamic]Job, stdin: ^os.File, stdout: ^os.File) -> (exit: bool) {
    command_str := command.args[0].value
    exit_console := false

    output := Output{}

    builtin_command : bool = false
    for c in Commands {
        if c == command_str do builtin_command = true
    }

    if command_str == Commands[Command.EXIT] {
        exit_console = true
    } else if command_str == Commands[Command.ECHO] {
        output = echo(command.args[1:])
    } else if command_str == Commands[Command.TYPE] {
        output = type(command.args[1:])
    } else if command_str == Commands[Command.PWD] {
        output = pwd()
    } else if command_str == Commands[Command.CD] {
        output = cd(command.args[1:])
    } else if command_str == Commands[Command.COMPLETE] {
        output = complete(command.args[1:], registered_completions)
    } else if command_str == Commands[Command.JOBS] {
        output = jobs(background_jobs)
    } else {
        if path, exists := check_external(command_str); exists {
            execute_program(command, stdin, stdout)
        } else {
            output = Output{stderr=fmt.aprintf("%s: command not found", command_str)}
        }
    }

    if builtin_command {
        os.write(stdout, transmute([]byte)output.stdout)
    }
    
    return exit_console
}