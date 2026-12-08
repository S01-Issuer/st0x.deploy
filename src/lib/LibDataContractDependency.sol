// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {DeployDependency, LibRainDeploy} from "rain-deploy-0.1.53/src/lib/LibRainDeploy.sol";
import {PREFIX_BYTES_LENGTH} from "rain-datacontract-0.2.1/src/lib/LibDataContract.sol";
import {Bytes} from "@openzeppelin-contracts-5.7.0/utils/Bytes.sol";

library LibDataContractDependency {
    /// A Zoltu-deployed LibDataContract: its runtime is the prefix's trailing 0x00 then the data.
    function dependency(bytes memory creationCode) internal pure returns (DeployDependency memory) {
        return DeployDependency({
            deployedAddress: LibRainDeploy.zoltuAddress(creationCode),
            runtimeCode: Bytes.slice(creationCode, PREFIX_BYTES_LENGTH - 1)
        });
    }
}
