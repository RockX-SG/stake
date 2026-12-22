# contracts
contracts of rockx

# EigenLayer dependency
The restaking contract uses the `eigenlayer-contracts` submodule pinned to the `feat/v1.14.0-disable-burn`
branch (`lib/eigenlayer-contracts/eigenlayer-contracts@v1.14.0-disable-burn`). Run
`git submodule update --init --recursive` after cloning.

The EigenLayer v1.14 interfaces import `SlashingLib`, which uses OpenZeppelin v4.9.0's `Math.mulDiv`.
This project otherwise uses OpenZeppelin v4.4.2, so its `Math.sol` path is remapped to the v4.9.0 copy from
the `pectra` project's OpenZeppelin submodule.
