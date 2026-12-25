with Ada.Finalization;
with Sparrow; use Sparrow;

package Coop_Commands is

   MAX_ARGUMENTS : constant := 32;
   MAX_OUTPUT    : constant := 1_048_576;

   Spawn_Error : exception;

   type Command is limited private;

   procedure Add (This : in out Command; Argument : Str);
   procedure Run (This : Command; Output : in out Buffer; Exit_Code : in out Integer; Input : Str := "");

private

   type Argument_List is array (1..MAX_ARGUMENTS) of Ptr_Str;

   type Command is new Ada.Finalization.Limited_Controlled with record
         Arguments : Argument_List := (others => null);
         Count     : Natural       := 0;
      end record;

   procedure Finalize (This : in out Command);

end;
