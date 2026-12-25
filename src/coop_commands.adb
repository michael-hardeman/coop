with Interfaces;
with Interfaces.C; use Interfaces.C;
with System;

package body Coop_Commands is

   use type System.Address;

   O_RDONLY   : constant := 0;
   O_CLOEXEC  : constant := 8#2000000#;
   EINTR      : constant := 4;
   CHUNK_SIZE : constant := 65_536;

   type Pipe_Ends    is array (0..1) of int;
   type Action_Space is array (1..32) of Interfaces.Unsigned_64;
   type Address_List is array (1..MAX_ARGUMENTS + 1) of System.Address;

   function C_Pipe2           (Ends : System.Address; Flags : int)                            return int
      with Import, Convention => C, External_Name => "pipe2";
   function C_Read            (File : int; Into : System.Address; Count : size_t)             return Interfaces.C.long
      with Import, Convention => C, External_Name => "read";
   function C_Write           (File : int; From : System.Address; Count : size_t)             return Interfaces.C.long
      with Import, Convention => C, External_Name => "write";
   function C_Close           (File : int)                                                    return int
      with Import, Convention => C, External_Name => "close";
   function C_Wait            (Process : int; Status : System.Address; Options : int)         return int
      with Import, Convention => C, External_Name => "waitpid";
   function C_Errno_Location                                                                  return System.Address
      with Import, Convention => C, External_Name => "__errno_location";
   function C_Actions_Init    (Actions : System.Address)                                      return int
      with Import, Convention => C, External_Name => "posix_spawn_file_actions_init";
   function C_Actions_Destroy (Actions : System.Address)                                      return int
      with Import, Convention => C, External_Name => "posix_spawn_file_actions_destroy";
   function C_Actions_Dup     (Actions : System.Address; File, Onto : int)                    return int
      with Import, Convention => C, External_Name => "posix_spawn_file_actions_adddup2";
   function C_Actions_Open    (Actions : System.Address; File : int; Path : System.Address;
                               Flags   : int;            Mode : unsigned)                     return int
      with Import, Convention => C, External_Name => "posix_spawn_file_actions_addopen";
   function C_Spawn           (Process     : System.Address;
                               File        : System.Address;
                               Actions     : System.Address;
                               Attributes  : System.Address;
                               Arguments   : System.Address;
                               Environment : System.Address)                                  return int
      with Import, Convention => C, External_Name => "posix_spawnp";

   C_Environment : System.Address
      with Import, Convention => C, External_Name => "environ";

   function Errno return int is
      VALUE : int with Import, Address => C_Errno_Location;
      begin
         return VALUE;
      end;

   procedure Close (File : int) is
      begin
         if C_Close (File) /= 0 then null; end if;
      end;

   procedure Add (This : in out Command; Argument : Str) is
      begin
         if This.Count = MAX_ARGUMENTS then raise Spawn_Error with "too many arguments"; end if;
         This.Count                  := This.Count + 1;
         This.Arguments (This.Count) := new Str'(To_C (Argument));
      end;

   procedure Feed (File : int; Input : Str) is
      Sent : Natural          := 0;
      Got  : Interfaces.C.long := 0;
      begin
         while Sent < Input'Length loop
            Got := C_Write (File, Input (Input'First + Sent)'Address, size_t (Input'Length - Sent));
            exit when Got < 0 and then Errno /= EINTR;
            if Got > 0 then Sent := Sent + Natural (Got); end if;
         end loop;
         Close (File);
      end;

   procedure Run (This : Command; Output : in out Buffer; Exit_Code : in out Integer; Input : Str := "") is
      DEV_NULL  : aliased constant Str := To_C ("/dev/null");
      Feeding   : aliased Pipe_Ends    := (others => -1);
      Ends      : aliased Pipe_Ends    := (others => -1);
      Actions   : aliased Action_Space := (others => 0);
      Arguments : aliased Address_List := (others => System.Null_Address);
      Process   : aliased int          := 0;
      Status    : aliased int          := 0;
      Chunk     : Str (1..CHUNK_SIZE);
      Got       : Interfaces.C.long    := 0;
      Failed    : Boolean              := False;
      begin
         if This.Count = 0 then raise Spawn_Error with "no program"; end if;
         for I in 1..This.Count loop
            Arguments (I) := This.Arguments (I).all'Address;
         end loop;
         if C_Pipe2 (Ends'Address, O_CLOEXEC) /= 0 then raise Spawn_Error with "pipe2 failed"; end if;
         if Input'Length > 0 and then C_Pipe2 (Feeding'Address, O_CLOEXEC) /= 0 then
            Close (Ends (0));
            Close (Ends (1));
            raise Spawn_Error with "pipe2 failed";
         end if;
         Failed := C_Actions_Init (Actions'Address) /= 0
                     or else (if Input'Length > 0 then C_Actions_Dup (Actions'Address, Feeding (0), 0) /= 0
                              else C_Actions_Open (Actions'Address, 0, DEV_NULL'Address, O_RDONLY, 0) /= 0)
                     or else C_Actions_Dup  (Actions'Address, Ends (1), 1) /= 0
                     or else C_Actions_Dup  (Actions'Address, Ends (1), 2) /= 0
                     or else C_Spawn (Process'Address, Arguments (1), Actions'Address, System.Null_Address,
                                      Arguments'Address, C_Environment) /= 0;
         if C_Actions_Destroy (Actions'Address) /= 0 then null; end if;
         Close (Ends (1));
         if Input'Length > 0 then Close (Feeding (0)); end if;
         if Failed then
            Close (Ends (0));
            if Input'Length > 0 then Close (Feeding (1)); end if;
            raise Spawn_Error with To_String (This.Arguments (1).all (1..This.Arguments (1)'Last - 1));
         end if;
         if Input'Length > 0 then Feed (Feeding (1), Input); end if;
         loop
            Got := C_Read (Ends (0), Chunk'Address, Chunk'Length);
            exit when Got = 0 or else (Got < 0 and then Errno /= EINTR);
            if Got > 0 and then Output.Length + Natural (Got) <= MAX_OUTPUT then
               Append (Output, Chunk (1..Natural (Got)));
            end if;
         end loop;
         Close (Ends (0));
         while C_Wait (Process, Status'Address, 0) < 0 loop
            exit when Errno /= EINTR;
         end loop;
         Exit_Code := (if Status mod 128 = 0 then Integer (Status / 256 mod 256) else -1);
      end;

   procedure Finalize (This : in out Command) is
      begin
         for I in 1..This.Count loop
            Free (This.Arguments (I));
         end loop;
         This.Count := 0;
      end;

end;
